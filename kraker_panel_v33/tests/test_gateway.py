import asyncio
import base64
import os
from pathlib import Path
import ssl
import struct
import subprocess
import tempfile
import unittest
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "lib"))
import gateway


def mask_frame(opcode, payload, fin=True):
    mask = b"abcd"
    length = len(payload)
    if length < 126:
        header = bytes([length | 128])
    else:
        header = b"\xfe" + struct.pack("!H", length)
    return bytes([(128 if fin else 0) | opcode]) + header + mask + bytes(v ^ mask[i % 4] for i, v in enumerate(payload))


class TestGateway(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        cert, key = (os.path.join(self.tmp.name, name) for name in ("cert.pem", "key.pem"))
        subprocess.run(["openssl", "req", "-x509", "-nodes", "-newkey", "rsa:2048",
                        "-keyout", key, "-out", cert, "-subj", "/CN=localhost", "-days", "1"],
                       check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

        async def echo(r, w):
            try:
                w.write(b"SSH-2.0-fake\r\n")
                await w.drain()
                while data := await r.read(65536):
                    w.write(data)
                    await w.drain()
            finally:
                w.close()
                await w.wait_closed()

        self.ssh = await asyncio.start_server(echo, "127.0.0.1", 0)
        self.g = gateway.Gateway(self.ssh.sockets[0].getsockname()[1], 10)
        self.tls = await asyncio.start_server(self.g.handle, "127.0.0.1", 0, ssl=gateway.context(cert, key))
        self.client = ssl.create_default_context(cafile=cert)
        self.client.check_hostname = False
        self.writers = []

    async def asyncTearDown(self):
        for w in self.writers:
            await gateway.close(w)
        await asyncio.sleep(.1)
        for srv in (self.ssh, self.tls):
            srv.close()
            await srv.wait_closed()
        self.tmp.cleanup()

    async def connect(self):
        r, w = await asyncio.open_connection("127.0.0.1", self.tls.sockets[0].getsockname()[1], ssl=self.client, server_hostname="localhost")
        self.writers.append(w)
        return r, w

    async def read(self, reader, n):
        return await asyncio.wait_for(reader.readexactly(n), 3)

    async def test_direct_server_first(self):
        r, w = await self.connect()
        self.assertEqual(await self.read(r, 14), b"SSH-2.0-fake\r\n")
        w.write(b"gaming"); await w.drain()
        self.assertEqual(await self.read(r, 6), b"gaming")

    async def test_direct_client_first(self):
        r, w = await self.connect()
        w.write(b"SSH-2.0-client\r\n"); await w.drain()
        self.assertEqual(await self.read(r, 14), b"SSH-2.0-fake\r\n")
        self.assertEqual(await self.read(r, 16), b"SSH-2.0-client\r\n")

    async def test_legacy_fragment_and_pipelined_data(self):
        r, w = await self.connect()
        w.write(b"G"); await w.drain(); await asyncio.sleep(.03)
        w.write(b"ET / HTTP/1.1\r\nHost: test\r\n\r\nhello"); await w.drain()
        self.assertEqual(await self.read(r, len(gateway.LEGACY_REPLY)), gateway.LEGACY_REPLY)
        self.assertEqual(await self.read(r, 14), b"SSH-2.0-fake\r\n")
        self.assertEqual(await self.read(r, 5), b"hello")

    async def test_websocket_binary_and_ping(self):
        r, w = await self.connect()
        key = b"dGhlIHNhbXBsZSBub25jZQ=="
        w.write(b"GET /ws HTTP/1.1\r\nHost: localhost\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: " + key + b"\r\n\r\n"); await w.drain()
        headers = await asyncio.wait_for(r.readuntil(b"\r\n\r\n"), 3)
        self.assertIn(b"Sec-WebSocket-Accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=", headers)
        self.assertEqual(await self.read(r, 16), gateway.frame(2, b"SSH-2.0-fake\r\n"))
        w.write(mask_frame(9, b"ping")); await w.drain()
        self.assertEqual(await self.read(r, 6), gateway.frame(10, b"ping"))
        w.write(mask_frame(2,b"abc",False)); await w.drain()
        self.assertEqual(await self.read(r,5), gateway.frame(2,b"abc"))
        w.write(mask_frame(0,b"def")); await w.drain()
        self.assertEqual(await self.read(r,5), gateway.frame(2,b"def"))

    async def test_websocket_invalid_mask(self):
        r = asyncio.StreamReader()
        r.feed_data(b"\x82\x01x"); r.feed_eof()
        with self.assertRaises(ValueError):
            await gateway.read_frame(r)

    async def test_concurrent_sessions(self):
        async def session(n):
            r,w = await self.connect()
            await self.read(r,14)
            payload = bytes([n]) * 2048
            w.write(payload); await w.drain()
            self.assertEqual(await self.read(r,len(payload)),payload)
        await asyncio.gather(*(session(n) for n in range(5)))


if __name__ == "__main__":
    unittest.main(verbosity=2)
