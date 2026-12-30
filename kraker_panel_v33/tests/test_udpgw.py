"""Verify diagnostic PacketProto client with a local simulated relay; not actual BadVPN."""
import socket
import struct
import threading
import unittest
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "lib"))
import udpgw_check


class TestRelay(unittest.TestCase):
    def test_udp_roundtrip(self):
        with socket.socket() as srv:
            srv.bind(("127.0.0.1", 0))
            srv.listen(1)
            srv.settimeout(3)
            errors = []
            def echo():
                try:
                    with srv.accept()[0] as conn, socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
                        conn.settimeout(3)
                        udp.settimeout(3)
                        size, = struct.unpack("<H", udpgw_check.read_exact(conn, 2))
                        data = udpgw_check.read_exact(conn, size)
                        addr = socket.inet_ntoa(data[3:7])
                        port, = struct.unpack("!H", data[7:9])
                        udp.sendto(data[9:], (addr,port))
                        reply,_ = udp.recvfrom(512)
                        resp = data[:9] + reply
                        conn.sendall(struct.pack("<H",len(resp)) + resp)
                except Exception as e:
                    errors.append(e)
            t = threading.Thread(target=echo)
            t.start()
            try:
                self.assertGreaterEqual(udpgw_check.check(srv.getsockname()[1]),0)
            finally:
                t.join(4)
            self.assertFalse(t.is_alive())
            self.assertEqual(errors,[])

if __name__ == "__main__":
    unittest.main(verbosity=2)
