#!/usr/bin/python3
"""TLS -> local SSH. Legacy HTTP upgrade retained; RFC6455 at explicit /ws."""
import asyncio
import base64
import hashlib
import os
import socket
import ssl
import struct
import sys

BUFFER = 65536
HEADER_LIMIT = 16384
FRAME_LIMIT = 1024 * 1024
LEGACY_REPLY = b"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n\r\n"
METHODS = (b"GET ", b"POST ", b"CONNECT ", b"HEAD ", b"PUT ", b"OPTIONS ", b"PATCH ")
GUID = b"258EAFA5-E914-47DA-95CA-C5AB0DC85B11"


def context(cert, key):
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.minimum_version = ssl.TLSVersion.TLSv1_2
    ctx.load_cert_chain(cert, key)
    ctx.options |= ssl.OP_NO_COMPRESSION
    return ctx


def ws_accept(key):
    if len(base64.b64decode(key, validate=True)) != 16:
        raise ValueError("invalid WebSocket key")
    return base64.b64encode(hashlib.sha1(key + GUID).digest())


def upgrade(header):
    """Only explicit /ws with a key uses framing; other old payloads remain raw."""
    lines = header.split(b"\r\n")
    fields = {}
    for line in lines[1:]:
        if b":" in line:
            name, value = line.split(b":", 1)
            name = name.strip().lower()
            if name in fields:
                fields[name] += b"," + value.strip()
            else:
                fields[name] = value.strip()
    request = lines[0].split()
    if len(request) >= 2 and request[1].split(b"?", 1)[0] == b"/ws" and b"sec-websocket-key" in fields:
        if (len(request) != 3 or request[0] != b"GET" or request[2] != b"HTTP/1.1"
                or fields.get(b"upgrade", b"").lower() != b"websocket"
                or b"upgrade" not in [v.strip().lower() for v in fields.get(b"connection", b"").split(b",")]
                or fields.get(b"sec-websocket-version") != b"13"):
            raise ValueError("invalid WebSocket upgrade")
        return True, LEGACY_REPLY[:-2] + b"Sec-WebSocket-Accept: " + ws_accept(fields[b"sec-websocket-key"]) + b"\r\n\r\n"
    return False, LEGACY_REPLY


async def initial(reader):
    """Bounded detection; SSH server-first clients keep original 200ms grace."""
    try:
        data = await asyncio.wait_for(reader.read(1), .2)
    except asyncio.TimeoutError:
        return False, b"", b""
    if not data:
        raise EOFError
    deadline = asyncio.get_running_loop().time() + 3
    while any(method.startswith(data) for method in METHODS) and not any(data.startswith(method) for method in METHODS):
        more = await asyncio.wait_for(reader.read(1), max(.001, deadline - asyncio.get_running_loop().time()))
        if not more:
            raise EOFError
        data += more
    if not any(data.startswith(method) for method in METHODS):
        return False, b"", data
    # readuntil keeps bytes after the header in StreamReader; no lost pipelined data.
    data += await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), max(.001, deadline - asyncio.get_running_loop().time()))
    if len(data) > HEADER_LIMIT:
        raise ValueError("HTTP header too large")
    framed, response = upgrade(data)
    return framed, response, b""


def frame(opcode, payload=b""):
    n = len(payload)
    prefix = bytes([0x80 | opcode])
    if n < 126:
        return prefix + bytes([n]) + payload
    if n <= 65535:
        return prefix + b"\x7e" + struct.pack("!H", n) + payload
    return prefix + b"\x7f" + struct.pack("!Q", n) + payload


async def read_frame(reader):
    h, length = await reader.readexactly(2)
    final, opcode = bool(h & 0x80), h & 0x0f
    if h & 0x70 or not length & 0x80:
        raise ValueError("unmasked or reserved WebSocket frame")
    length &= 0x7f
    if length == 126:
        length, = struct.unpack("!H", await reader.readexactly(2))
        if length < 126:
            raise ValueError("noncanonical length")
    elif length == 127:
        length, = struct.unpack("!Q", await reader.readexactly(8))
        if length <= 65535:
            raise ValueError("noncanonical length")
    if length > FRAME_LIMIT or (opcode >= 8 and (length > 125 or not final)):
        raise ValueError("frame too large")
    mask = await reader.readexactly(4)
    data = await reader.readexactly(length)
    return final, opcode, bytes(x ^ mask[i % 4] for i, x in enumerate(data))


async def send(writer, data):
    writer.write(data)
    await asyncio.wait_for(writer.drain(), 30)


async def raw_pipe(reader, writer, framed=False):
    while True:
        data = await reader.read(BUFFER)
        if not data:
            return
        await send(writer, frame(2, data) if framed else data)


async def ws_pipe(reader, remote, client):
    fragmented = False
    while True:
        final, opcode, data = await read_frame(reader)
        if opcode == 8:
            if len(data) == 1:
                raise ValueError("invalid close frame")
            await send(client, frame(8, data))
            return
        if opcode == 9:
            await send(client, frame(10, data))
            continue
        if opcode == 10:
            continue
        # SSH binary stream only; support fragmented binary messages.
        if opcode == 2 and not fragmented:
            fragmented = not final
        elif opcode == 0 and fragmented:
            fragmented = not final
        else:
            raise ValueError("unsupported opcode or fragmentation")
        if data:
            await send(remote, data)


def tune(writer):
    sock = writer.get_extra_info("socket")
    if sock:
        sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_KEEPALIVE, 1)


async def close(writer):
    if writer is None:
        return
    writer.close()
    try:
        await asyncio.wait_for(writer.wait_closed(), 2)
    except (OSError, asyncio.TimeoutError):
        writer.transport.abort()


class Gateway:
    def __init__(self, target_port, max_connections=200):
        self.target_port = target_port
        self.maximum = max_connections
        self.active = 0

    async def handle(self, reader, writer):
        if self.active >= self.maximum:
            await close(writer)
            return
        self.active += 1
        remote = None
        tasks = []
        try:
            tune(writer)
            framed, response, pending = await initial(reader)
            upstream, remote = await asyncio.wait_for(
                asyncio.open_connection("127.0.0.1", self.target_port), 5)
            tune(remote)
            if response:
                await send(writer, response)
            if pending:
                await send(remote, pending)
            tasks = [asyncio.create_task(ws_pipe(reader, remote, writer) if framed else raw_pipe(reader, remote)),
                     asyncio.create_task(raw_pipe(upstream, writer, framed))]
            # No artificial idle timeout: SSH keepalives retain legitimate sessions.
            _, rest = await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
            for task in rest:
                task.cancel()
        except (OSError, EOFError, ValueError, asyncio.TimeoutError, asyncio.IncompleteReadError, asyncio.LimitOverrunError):
            pass
        finally:
            for task in tasks:
                task.cancel()
            if tasks:
                await asyncio.gather(*tasks, return_exceptions=True)
            await asyncio.gather(close(remote), close(writer), return_exceptions=True)
            self.active -= 1


async def serve(port, ctx, target_port, maximum):
    gateway = Gateway(target_port, maximum)
    server = await asyncio.start_server(gateway.handle, "0.0.0.0", port, ssl=ctx,
                                       ssl_handshake_timeout=8, limit=HEADER_LIMIT, backlog=256)
    async with server:
        print(f"KRAKER TLS TCP {port} -> SSH local {target_port}", flush=True)
        await server.serve_forever()


if __name__ == "__main__":
    if len(sys.argv) != 6 or sys.argv[4] != "127.0.0.1":
        sys.exit("Uso: gateway.py puerto cert key 127.0.0.1 puerto_destino")
    port, target = int(sys.argv[1]), int(sys.argv[5])
    maximum = int(os.environ.get("KRAKER_MAX_CONNS", "200"))
    if not (1 <= port <= 65535 and 1 <= target <= 65535 and 1 <= maximum <= 500):
        sys.exit("Puerto o límite inválido")
    asyncio.run(serve(port, context(sys.argv[2], sys.argv[3]), target, maximum))
