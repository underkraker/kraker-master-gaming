"""Native executable tests with simulated PacketProto relay on local loopback."""
import socket
import struct
import subprocess
import sys
import threading
from pathlib import Path

BIN = Path(sys.argv[1] if len(sys.argv) > 1 else "./kraker-blood").resolve()
PORTS = (7100, 7200, 7300)

def run(*args):
    return subprocess.run([str(BIN), *args], text=True, capture_output=True, timeout=60)

def read_exact(sock, n):
    out = bytearray()
    while len(out) < n:
        part = sock.recv(n - len(out))
        if not part:
            raise EOFError("closed")
        out.extend(part)
    return bytes(out)

def relay(srv, errors):
    try:
        for _ in range(5):
            conn, _ = srv.accept()
            with conn, socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
                conn.settimeout(5)
                udp.settimeout(5)
                n = struct.unpack("<H", read_exact(conn, 2))[0]
                frame = read_exact(conn, n)
                assert frame[:3] == b"\x00\x01\x00"
                address = socket.inet_ntoa(frame[3:7])
                port = struct.unpack("!H", frame[7:9])[0]
                assert address == "127.0.0.1"
                udp.sendto(frame[9:], (address, port))
                data, _ = udp.recvfrom(512)
                reply = struct.pack("<H", n) + frame[:9] + data
                # Deliberately split TCP reply across writes.
                conn.sendall(reply[:1])
                conn.sendall(reply[1:3])
                conn.sendall(reply[3:])
    except Exception as exc:
        errors.append(repr(exc))

def main():
    r = run("stats", "5", "1000", "3000", "2000")
    assert r.returncode == 1 and "OK 3/5" in r.stdout and "variacion (us)=1500" in r.stdout, r
    r = run("watchdog-sim", "degraded", "0", "500")
    assert r.returncode == 0 and "sin reiniciar" in r.stdout, r
    r = run("status")
    assert r.returncode == 0 and "Congestion TCP:" in r.stdout, r
    print("CLI y politica no destructiva: OK")
    servers, threads, errors = [], [], []
    try:
        for p in PORTS:
            srv = socket.socket()
            srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            srv.bind(("127.0.0.1", p))
            srv.listen()
            srv.settimeout(15)
            servers.append(srv)
        for srv in servers:
            thread = threading.Thread(target=relay, args=(srv, errors), daemon=True)
            thread.start()
            threads.append(thread)
        r = run("probe")
        for thread in threads:
            thread.join(1)
        print(r.stdout, end="")
        assert r.returncode == 0 and r.stdout.count("OK 5/5") == 3, (r.stdout, r.stderr, r.returncode)
        assert not errors and all(not t.is_alive() for t in threads), errors
    finally:
        for server in servers:
            server.close()
    r = run("probe")
    assert r.returncode == 1 and r.stdout.count("OK 0/5") == 3, r
    print("Relay simulado 3 puertos, 15 rondas y puertos caidos: OK")

if __name__ == "__main__":
    main()
