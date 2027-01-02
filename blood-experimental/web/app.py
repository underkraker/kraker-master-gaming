"""Private, read-only KRAKER dashboard. Serve only through SSH loopback."""
from __future__ import annotations

import base64
import hmac
import ipaddress
import json
import os
from pathlib import Path
import re
import socket
import subprocess
import threading
import time

from fastapi import FastAPI, Request
from fastapi.responses import FileResponse, JSONResponse, PlainTextResponse
from starlette.concurrency import run_in_threadpool

HERE = Path(__file__).resolve().parent
BINARY = HERE / "kraker-blood"
SNAPSHOT = Path("/var/lib/kraker-web-data/status.json")
HOSTS = {"127.0.0.1:8787", "localhost:8787"}


def access_policy(request):
    """Private loopback by default; optional separately installed HTTPS listener."""
    direct = os.environ.get("KRAKER_DIRECT_IP")
    allowed = os.environ.get("KRAKER_ALLOWED_IP")
    host = request.headers.get("host", "")
    client = request.client.host if request.client else ""
    if direct is None and allowed is None:
        return (host in HOSTS and client == "127.0.0.1"), "http://" + host
    try:
        # Only IPv4 in this first direct-access installer.
        public = str(ipaddress.IPv4Address(direct))
        source = str(ipaddress.IPv4Address(allowed))
    except (ValueError, TypeError):
        return False, ""
    return (host == public + ":8443" and client == source
            and request.url.scheme == "https"), "https://" + public + ":8443"

UNITS = {
    "dropbear": "Dropbear SSH", "kraker-gateway": "Gateway TLS / WS",
    "kraker-ssl": "Stunnel TLS", "kraker-udp": "BadVPN",
    "kraker-watchdog.timer": "Watchdog", "fail2ban": "Fail2Ban",
}
PORTS = (80, 143, 442, 443, 7100, 7200, 7300)
app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)
probe_lock = threading.Lock()
last_probe = None
last_attempt = 0.0


def read(path, max_bytes=2048):
    try:
        with open(path, encoding="utf-8") as stream:
            return stream.read(max_bytes).strip()
    except (OSError, UnicodeError):
        return None


def command(args, deadline=3):
    """Fixed argv only; never takes command text from a browser."""
    try:
        p = subprocess.run(args, capture_output=True, text=True, timeout=deadline,
                           check=False, env={"PATH": "/usr/bin:/bin", "LANG": "C.UTF-8"})
        return p.returncode, p.stdout, p.stderr
    except (OSError, subprocess.TimeoutExpired):
        return -1, "", ""


def password():
    directory = os.environ.get("CREDENTIALS_DIRECTORY")
    if not directory:
        return None
    secret = read(Path(directory) / "password", 256)
    return secret if secret and len(secret) >= 32 else None


def authenticate(request):
    secret = password()
    auth = request.headers.get("authorization", "")
    if not secret or not auth.startswith("Basic ") or len(auth) > 1024:
        return False
    try:
        decoded = base64.b64decode(auth[6:], validate=True).decode("utf-8")
        user, provided = decoded.split(":", 1)
        return hmac.compare_digest(user.encode(), b"admin") & hmac.compare_digest(
            provided.encode(), secret.encode())
    except (ValueError, UnicodeError):
        return False


@app.middleware("http")
async def protect(request: Request, call_next):
    allowed, origin = access_policy(request)
    if not allowed:
        response = PlainTextResponse("Acceso desde origen no autorizado.", status_code=403)
    elif not authenticate(request):
        response = PlainTextResponse("Autenticación requerida.", status_code=401,
                                     headers={"WWW-Authenticate": 'Basic realm="KRAKER privado", charset="UTF-8"'})
    elif request.method == "POST" and (
        request.headers.get("origin") != origin
        or request.headers.get("x-kraker-action") != ("admin" if request.url.path == "/api/admin" else "diagnostic")
    ):
        response = PlainTextResponse("Origen no autorizado.", status_code=403)
    else:
        response = await call_next(request)
    response.headers.update({
        "Cache-Control": "no-store", "X-Content-Type-Options": "nosniff",
        "X-Frame-Options": "DENY", "Referrer-Policy": "no-referrer",
        "Content-Security-Policy": "default-src 'self'; script-src 'self'; style-src 'self'; "
                                   "connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'",
    })
    return response


def system_status():
    memory = {}
    for line in (read("/proc/meminfo", 16384) or "").splitlines():
        fields = line.split()
        if len(fields) >= 2 and fields[0] in ("MemTotal:", "MemAvailable:"):
            try:
                memory[fields[0][:-1]] = int(fields[1])
            except ValueError:
                pass
    total = memory.get("MemTotal")
    avail = memory.get("MemAvailable")
    used = round(100 * (total-avail)/total, 1) if total and avail is not None and 0 <= avail <= total else None
    load = (read("/proc/loadavg") or "").split()
    uptime = (read("/proc/uptime") or "").split()
    services = []
    for unit, name in UNITS.items():
        rc, stdout, _ = command(["/usr/bin/systemctl", "is-active", unit], 2)
        state = stdout.strip()
        services.append({"name": name, "state": state if state in {
            "active", "inactive", "failed", "activating", "deactivating", "unknown", "reloading"
        } else "unverified"})
    rc, stdout, _ = command(["/usr/bin/ss", "-H", "-ltn"], 2)
    listening = set()
    if rc == 0:
        for line in stdout.splitlines():
            fields = line.split()
            if len(fields) >= 4:
                match = re.search(r":(\d+)$", fields[3])
                if match:
                    listening.add(int(match.group(1)))
    snapshot = {}
    try:
        candidate = json.loads(read(SNAPSHOT, 4096) or "{}")
        if isinstance(candidate, dict) and isinstance(candidate.get("timestamp"), int):
            if 0 <= time.time()-candidate["timestamp"] <= 150:
                snapshot = candidate
    except (ValueError, TypeError):
        pass
    users = snapshot.get("registered_users")
    return {
        "access_mode": "HTTPS restringido" if os.environ.get("KRAKER_DIRECT_IP") else "SSH privado",
        "hostname": read("/proc/sys/kernel/hostname"),
        "os": next((line.partition("=")[2].strip('"') for line in
                    (read("/etc/os-release") or "").splitlines() if line.startswith("PRETTY_NAME=")), None),
        "memory_percent": used, "load_1m": load[0] if load else None,
        "uptime_seconds": float(uptime[0]) if uptime else None,
        "congestion": read("/proc/sys/net/ipv4/tcp_congestion_control"),
        "qdisc": read("/proc/sys/net/core/default_qdisc"),
        "blood": BINARY.is_file() and os.access(BINARY, os.X_OK),
        "registered_users": users if type(users) is int and users >= 0 else None,
        "services": services,
        "ports": [{"port": p, "listening": p in listening if rc == 0 else None} for p in PORTS],
        "probe": last_probe, "timestamp": int(time.time()),
    }


def parse_probe(output):
    pattern = re.compile(r"^TCP (7100|7200|7300): OK ([0-5])/5 \| fallos=([0-5]) \| RTT min/medio/max \(us\)=(\d+)/(\d+)/(\d+) \| variacion \(us\)=(\d+)$")
    samples = {}
    for line in output.splitlines():
        m = pattern.fullmatch(line)
        if not m:
            continue
        port, received, failures, low, mean, high, jitter = map(int, m.groups())
        if port in samples or received+failures != 5 or not 0 <= low <= mean <= high <= 6_000_000 or jitter > 6_000_000:
            return None
        samples[port] = {"port": port, "received": received, "attempts": 5,
                         "mean_us": mean if received else None, "jitter_us": jitter if received else None}
    if set(samples) != {7100, 7200, 7300}:
        return None
    rows = [samples[p] for p in (7100, 7200, 7300)]
    received = sum(r["received"] for r in rows)
    mean = sum(r["received"]*(r["mean_us"] or 0) for r in rows)/received if received else None
    return {"ports": rows, "received": received, "attempts": 15, "mean_us": mean,
            "timestamp": int(time.time())}


@app.get("/")
def index():
    return FileResponse(HERE / "index.html", media_type="text/html")


@app.get("/style.css")
def style():
    return FileResponse(HERE / "style.css", media_type="text/css")


@app.get("/app.js")
def javascript():
    return FileResponse(HERE / "app.js", media_type="text/javascript")


@app.get("/api/status")
def status():
    return system_status()


@app.post("/api/probe")
def probe():
    global last_probe, last_attempt
    if not probe_lock.acquire(blocking=False):
        return JSONResponse({"error": "Ya hay una prueba en ejecución."}, status_code=409)
    try:
        if time.monotonic() - last_attempt < 20:
            return JSONResponse({"error": "Espera 20 segundos entre pruebas."}, status_code=429)
        last_attempt = time.monotonic()
        last_probe = None
        if not BINARY.is_file():
            return JSONResponse({"error": "Ejecutable Blood no instalado."}, status_code=503)
        rc, stdout, _ = command([str(BINARY), "probe"], 55)
        result = parse_probe(stdout) if rc in (0, 1) else None
        if result is None:
            return JSONResponse({"error": "Prueba incompleta. Revisa el menú de terminal."}, status_code=502)
        last_probe = result
        return result
    finally:
        probe_lock.release()

BROKER = "/run/kraker-web-control.sock"

def admin_call(payload):
    data = json.dumps(payload, ensure_ascii=True, separators=(",", ":")).encode()
    if len(data) > 8192:
        return {"ok":False,"message":"Solicitud demasiado grande."}
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
            client.settimeout(5)
            client.connect(BROKER)
            client.sendall(data+b"\n")
            client.settimeout(330)
            reply = bytearray()
            while b"\n" not in reply and len(reply) <= 65536:
                part = client.recv(min(4096,65537-len(reply)))
                if not part:
                    break
                reply.extend(part)
            if not reply.endswith(b"\n") or len(reply)>65536:
                raise ValueError()
            result=json.loads(reply)
            if not isinstance(result,dict) or not isinstance(result.get("ok"),bool):
                raise ValueError()
            return result
    except (OSError,ValueError):
        return {"ok":False,"message":"Administrador no disponible o tiempo agotado. Comprueba el estado antes de repetir."}


@app.post("/api/admin")
async def administration(request: Request):
    if request.headers.get("content-type","").split(";",1)[0] != "application/json":
        return JSONResponse({"ok":False,"message":"Formato no autorizado."},status_code=415)
    data=bytearray()
    async for chunk in request.stream():
        data.extend(chunk)
        if len(data)>8192:
            return JSONResponse({"ok":False,"message":"Solicitud demasiado grande."},status_code=413)
    try:
        payload=json.loads(data)
    except (ValueError,UnicodeError):
        return JSONResponse({"ok":False,"message":"JSON inválido."},status_code=400)
    if not isinstance(payload,dict):
        return JSONResponse({"ok":False,"message":"Solicitud inválida."},status_code=400)
    return await run_in_threadpool(admin_call,payload)
