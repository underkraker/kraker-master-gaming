"""Local ASGI tests: no VPS services, no real network actions."""
import asyncio
import json
import os
from pathlib import Path
import tempfile
import time

import httpx
import app as web

SAMPLE = """Diagnostico BadVPN local: no es ping al juego.
TCP 7100: OK 5/5 | fallos=0 | RTT min/medio/max (us)=170/231/291 | variacion (us)=51
TCP 7200: OK 5/5 | fallos=0 | RTT min/medio/max (us)=132/231/314 | variacion (us)=84
TCP 7300: OK 5/5 | fallos=0 | RTT min/medio/max (us)=170/245/381 | variacion (us)=88
"""

async def main():
    with tempfile.TemporaryDirectory() as directory:
        p = Path(directory)
        secret = "x"*48
        (p/"password").write_text(secret)
        os.environ["CREDENTIALS_DIRECTORY"] = directory
        web.SNAPSHOT = p/"status.json"
        web.SNAPSHOT.write_text(json.dumps({"registered_users": 2, "timestamp": int(time.time())}))
        web.BINARY = p/"kraker-blood"
        web.BINARY.touch()
        web.BINARY.chmod(0o700)
        def mock_command(args, deadline=3):
            if args[0].endswith("systemctl"):
                return 0, "active\n", ""
            if args[0].endswith("ss"):
                return 0, "LISTEN 0 128 127.0.0.1:7100 0.0.0.0:*\n", ""
            if args == [str(web.BINARY), "probe"]:
                return 0, SAMPLE, ""
            raise AssertionError(args)
        web.command = mock_command
        auth = ("admin", secret)
        t = httpx.ASGITransport(app=web.app, client=("127.0.0.1", 1234))
        async with httpx.AsyncClient(transport=t, base_url="http://127.0.0.1:8787") as c:
            assert (await c.get("/")).status_code == 401
            assert (await c.get("/api/status", auth=("admin", "wrong"))).status_code == 401
            assert (await c.get("/api/status", auth=auth, headers={"Host":"example.com"})).status_code == 403
            r = await c.get("/", auth=auth)
            assert r.status_code == 200 and "KRAKER MASTER" in r.text
            assert "frame-ancestors 'none'" in r.headers["content-security-policy"]
            assert (await c.get("/app.js", auth=auth)).status_code == 200
            assert (await c.get("/style.css", auth=auth)).status_code == 200
            s = (await c.get("/api/status", auth=auth)).json()
            assert s["registered_users"] == 2
            assert s["ports"][-3] == {"port":7100,"listening":True}
            assert s["probe"] is None
            assert (await c.post("/api/probe", auth=auth)).status_code == 403
            headers={"Origin":"http://127.0.0.1:8787","X-Kraker-Action":"diagnostic"}
            assert (await c.post("/api/probe", auth=auth, headers={**headers,"Origin":"http://evil.test"})).status_code == 403
            web.last_attempt = -1000
            r = await c.post("/api/probe", auth=auth, headers=headers)
            assert r.status_code == 200, r.text
            assert r.json()["received"] == 15
            assert abs(r.json()["mean_us"]-235.6666)<.01
            assert (await c.post("/api/probe", auth=auth, headers=headers)).status_code == 429
            assert (await c.get("/api/status", auth=auth)).json()["probe"]["received"]==15
            assert (await c.post("/api/exec", auth=auth, headers=headers)).status_code == 404
            seen=[]
            web.admin_call=lambda data: seen.append(data) or {"ok":True,"message":"simulado"}
            admin_headers={"Origin":"http://127.0.0.1:8787","X-Kraker-Action":"admin"}
            assert (await c.post("/api/admin",auth=auth,headers=headers,json={"action":"users.list"})).status_code == 403
            assert (await c.post("/api/admin",auth=auth,headers={**admin_headers,"Origin":"http://evil.test"},json={"action":"users.list"})).status_code == 403
            assert (await c.post("/api/admin",auth=auth,headers=admin_headers,json={"action":"users.list"})).json()["ok"]
            assert seen==[{"action":"users.list"}]
            assert (await c.post("/api/admin",auth=auth,headers=admin_headers,json={"action":"x"*9000})).status_code == 413
            assert web.parse_probe(SAMPLE.replace("5/5","0/5")) is None
            assert web.parse_probe(SAMPLE+SAMPLE) is None
        t2 = httpx.ASGITransport(app=web.app, client=("192.0.2.1", 4321))
        async with httpx.AsyncClient(transport=t2, base_url="http://127.0.0.1:8787") as c:
            assert (await c.get("/", auth=auth)).status_code == 403
        # Direct TLS mode: only the configured client IP, exact TLS origin
        # and host are accepted. Preserve private defaults when env absent.
        os.environ["KRAKER_DIRECT_IP"] = "192.0.2.10"
        os.environ["KRAKER_ALLOWED_IP"] = "198.51.100.20"
        try:
            direct = httpx.ASGITransport(app=web.app, client=("198.51.100.20", 1234))
            async with httpx.AsyncClient(transport=direct, base_url="https://192.0.2.10:8443") as c:
                assert (await c.get("/")).status_code == 401
                assert (await c.get("/", auth=auth)).status_code == 200
                assert (await c.get("/api/status", auth=auth, headers={"Host":"localhost:8787"})).status_code == 403
                assert (await c.post("/api/probe", auth=auth, headers={"Origin":"http://192.0.2.10:8443","X-Kraker-Action":"diagnostic"})).status_code == 403
                web.last_attempt = -1000
                assert (await c.post("/api/probe", auth=auth, headers={"Origin":"https://192.0.2.10:8443","X-Kraker-Action":"diagnostic"})).status_code == 200
                assert (await c.get("http://192.0.2.10:8443/", auth=auth)).status_code == 403
            blocked = httpx.ASGITransport(app=web.app, client=("198.51.100.21", 1234))
            async with httpx.AsyncClient(transport=blocked, base_url="https://192.0.2.10:8443") as c:
                assert (await c.get("/", auth=auth)).status_code == 403
        finally:
            os.environ.pop("KRAKER_DIRECT_IP", None)
            os.environ.pop("KRAKER_ALLOWED_IP", None)
    print("OK: auth, loopback/Host, direct HTTPS allowlist, CSRF, assets, data, probe, cooldown, no shell endpoint.")

if __name__=="__main__":
    asyncio.run(main())
