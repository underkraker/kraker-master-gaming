"""Local PacketProto/BadVPN IPv4 UDP round-trip check."""
import secrets
import socket
import struct
import sys
import time
import statistics
import argparse


def read_exact(sock, size):
    data = bytearray()
    while len(data) < size:
        chunk = sock.recv(size - len(data))
        if not chunk:
            raise OSError('BadVPN cerró la conexión')
        data.extend(chunk)
    return bytes(data)


def check(port):
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
        udp.bind(('127.0.0.1', 0))
        udp.settimeout(3)
        with socket.create_connection(('127.0.0.1', port), timeout=3) as tcp:
            token = secrets.token_bytes(24)
            frame = (struct.pack('<BH', 0, 1) + socket.inet_aton('127.0.0.1')
                     + struct.pack('!H', udp.getsockname()[1]) + token)
            tcp.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            start = time.monotonic_ns()
            tcp.sendall(struct.pack('<H', len(frame)) + frame)
            data, peer = udp.recvfrom(512)
            if data != token:
                raise ValueError('Datagrama de ida incorrecto')
            udp.sendto(token, peer)
            size, = struct.unpack('<H', read_exact(tcp, 2))
            if read_exact(tcp, size) != frame:
                raise ValueError('Datagrama de vuelta incorrecto')
            return (time.monotonic_ns() - start) / 1e6


def measure(port, samples):
    values = []
    failed = 0
    for _ in range(samples):
        try:
            values.append(check(port))
        except (OSError, ValueError, struct.error) as exc:
            failed += 1
            print(f"TCP {port}: {exc}", file=sys.stderr)
    if values:
        variation = [abs(b - a) for a, b in zip(values, values[1:])]
        jitter = f"{statistics.mean(variation):.2f} ms" if variation else "n/d"
        print(f"TCP {port}: {len(values)}/{samples} OK | RTT local min/med/max "
              f"{min(values):.2f}/{statistics.median(values):.2f}/{max(values):.2f} ms "
              f"| variación media {jitter} | fallos {failed}")
    return failed == 0


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Diagnóstico local del relay BadVPN (no es ping del juego)")
    parser.add_argument("ports", nargs="+", type=int)
    parser.add_argument("--samples", type=int, default=1)
    args = parser.parse_args()
    if not 1 <= args.samples <= 20 or any(not 1 <= p <= 65535 for p in args.ports):
        parser.error("Puerto o número de muestras inválido")
    results = [measure(p, args.samples) for p in args.ports]
    sys.exit(0 if all(results) else 1)
