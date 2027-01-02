"""Root-only systemd socket broker for explicitly allowed KRAKER actions."""
from __future__ import annotations

import json
import os
from pathlib import Path
import pwd
import re
import secrets
import signal
import socket
import stat
import subprocess
import sys
import threading
import ipaddress

PANEL = Path("/opt/kraker")
DB = Path("/etc/kraker/users.db")
MAX_REQUEST = 8192
MAX_REPLY = 64 * 1024
NAME = re.compile(r"[a-z_][a-z0-9_-]{0,31}\Z")
UNITS = {"dropbear", "kraker-ssl", "kraker-gateway", "kraker-udp", "fail2ban", "kraker-watchdog.timer"}
RESERVED = {7100, 7200, 7300, 8787, 8443}
READ_ACTIONS = {"users.list", "ports.status", "service.logs", "bbr.status", "watchdog.status",
                "tty.diagnose", "p2p.diagnose", "system.diagnose", "badvpn.verify"}
# Exact module + argv combinations; no arbitrary shell or argument field.
MODULES = {
    "quick.install": ("quickstart", "--yes"),
    "ssl.gateway": ("ssl", "--auto-python", "--reconfigure"),
    "ssl.stunnel": ("ssl", "--auto-stunnel", "--reconfigure"),
    "badvpn.install": ("badvpn", "--yes"),
    "badvpn.verify": ("badvpn", "--check"),
    "badvpn.reconfigure": ("badvpn", "--reconfigure"),
    "dropbear.configure": ("dropbear", "--yes"),
    "ports.standard": ("ports", "--apply"),
    "security.configure": ("security",),
    "bbr.apply": ("net_tune",),
    "bbr.status": ("net_tune", "--status"),
    "bbr.revert": ("net_tune", "--revert"),
    "watchdog.install": ("watchdog", "--install"),
    "watchdog.remove": ("watchdog", "--remove"),
    "watchdog.status": ("watchdog", "--status"),
    "tty.diagnose": ("antimulti",),
    "p2p.diagnose": ("torrentblock",),
    "system.diagnose": ("diagnose",),
    "package.prepare": ("installdist",),
    "users.expired": ("users", "--clean"),
}

class Rejected(Exception):
    pass

def trusted(path: Path, directory=False):
    try:
        s = path.lstat()
    except OSError:
        raise Rejected("Archivo del panel no disponible.")
    if s.st_uid != 0 or s.st_mode & 0o022 or not (
        stat.S_ISDIR(s.st_mode) if directory else stat.S_ISREG(s.st_mode)
    ):
        raise Rejected("Archivo del panel no confiable; revisa su instalación.")

def run(args, data="", timeout=300):
    # No shell interpolation, no environment supplied by the browser.
    try:
        p = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                             stderr=subprocess.STDOUT, text=True, errors="replace",
                             start_new_session=True, env={"PATH":"/usr/sbin:/usr/bin:/sbin:/bin",
                                                          "LANG":"C.UTF-8","TERM":"dumb","HOME":"/root"})
        try:
            output, _ = p.communicate(data, timeout=timeout)
        except subprocess.TimeoutExpired:
            os.killpg(p.pid, signal.SIGTERM)
            try:
                p.communicate(timeout=10)
            except subprocess.TimeoutExpired:
                os.killpg(p.pid, signal.SIGKILL)
                p.communicate()
            return False, "Tiempo de espera agotado; revisa el servicio antes de repetir."
        output = re.sub(r"\x1b\[[0-9;?]*[A-Za-z]", "", output)
        return p.returncode == 0, output[-14000:]
    except OSError:
        return False, "No se pudo ejecutar la operación."

def module(name, *args, data=""):
    for directory in (PANEL, PANEL/"modules", PANEL/"lib"):
        trusted(directory, True)
    path = PANEL/"modules"/(name+".sh")
    trusted(path)
    trusted(PANEL/"lib"/"common.sh")
    return run(["/bin/bash",str(path),*args],data)

def records():
    try:
        trusted(DB)
        result = []
        with DB.open(encoding="utf-8",errors="replace") as f:
            for line in f:
                fields = line.rstrip("\n").split("|")
                if len(fields) >= 4 and NAME.fullmatch(fields[0]):
                    name, expires, tty = fields[0], fields[2], fields[3]
                    uid = fields[4] if len(fields)>4 else ""
                    result.append({"name":name,"expires":expires,"tty":tty,"uid":uid})
        return result
    except OSError:
        raise Rejected("No se pudo leer la base de usuarios.")

def managed(rec):
    try:
        account = pwd.getpwnam(rec["name"])
        if not (rec["uid"].isdigit() and account.pw_uid==int(rec["uid"])>=1000):
            return False
        ok, groups=run(["/usr/bin/id","-nG",rec["name"]],timeout=5)
        return ok and bool(groups.split()) and set(groups.split()) <= {rec["name"],"users"}
    except (KeyError, ValueError):
        return False

def integer(value, lo, hi):
    if type(value) is not int or not lo <= value <= hi:
        raise Rejected("Parámetro numérico fuera de rango.")
    return value

def username(value):
    if not isinstance(value,str) or not NAME.fullmatch(value):
        raise Rejected("Nombre inválido: 1–32 letras minúsculas, números, guion o guion bajo.")
    return value

def exact(req, allowed):
    if set(req) - set(allowed) - {"action","confirm"}:
        raise Rejected("Parámetros no permitidos.")

def message(ok, output):
    return {"ok":bool(ok),"message":output.strip() or ("Operación completada." if ok else "Operación fallida.")}

def dispatch(req):
    if not isinstance(req,dict) or not isinstance(req.get("action"),str):
        raise Rejected("Solicitud inválida.")
    action = req["action"]
    if action not in READ_ACTIONS and req.get("confirm") != "APLICAR":
        raise Rejected("Confirma explícitamente la acción.")
    if action == "users.list":
        exact(req, ())
        users = records()
        return {"ok":True,"users":[{"name":r["name"],"expires":r["expires"],"tty":r["tty"],"managed":managed(r)} for r in users]}
    if action == "users.create":
        exact(req, ("name","days","tty","password"))
        name=username(req.get("name"))
        days=integer(req.get("days"),1,3650)
        tty=integer(req.get("tty"),1,99)
        password=req.get("password","")
        if not isinstance(password,str):
            raise Rejected("Contraseña inválida.")
        if not password:
            password=secrets.token_urlsafe(24)
        # Reject whitespace/control characters and field separators. Module reads
        # lines; escape sequences or extra lines must never reach its prompts.
        if not 12 <= len(password) <= 128 or not all(33<=ord(c)<=126 and c not in ":|" for c in password):
            raise Rejected("Contraseña de 12–128 caracteres ASCII, sin espacios, : ni |.")
        try:
            pwd.getpwnam(name)
            raise Rejected("Ese usuario ya existe en el sistema.")
        except KeyError:
            pass
        if any(r["name"]==name for r in records()):
            raise Rejected("Ese usuario ya existe en el registro.")
        ok, _ = module("users",data=f"1\n{name}\n{password}\n{days}\n{tty}\ns\n0\n")
        created=next((r for r in records() if r["name"]==name),None)
        if not ok or not created or not managed(created):
            return message(False,"No se confirmó la creación. Revisa el registro desde la terminal; no repitas a ciegas.")
        return {"ok":True,"message":"Cuenta Linux creada con shell Bash y acceso SSH.","user":name,
                "password":password,"expires":created["expires"]}
    if action == "users.delete":
        exact(req,("name",))
        name=username(req.get("name"))
        rec=next((r for r in records() if r["name"]==name),None)
        if not rec or not managed(rec):
            raise Rejected("No es una cuenta administrada no privilegiada.")
        ok,_=module("users",data=f"2\n{name}\nELIMINAR\n0\n")
        try:
            pwd.getpwnam(name)
            gone=False
        except KeyError:
            gone=True
        return message(ok and gone and not any(r["name"]==name for r in records()),
                       "Cuenta eliminada; home conservado." if gone else "No se pudo eliminar; comprueba si tiene sesiones activas.")
    if action == "ports.status":
        exact(req,())
        return message(*run(["/usr/sbin/ufw","status","numbered"],timeout=10))
    if action == "ports.allow":
        exact(req,("port","protocol","source"))
        port=integer(req.get("port"),1,65535)
        proto=req.get("protocol")
        if proto not in ("tcp","udp") or port in RESERVED:
            raise Rejected("Protocolo no válido o puerto reservado para el relay/admin.")
        # No Internet-wide custom openings. For standard SSH/TLS use original module.
        src=req.get("source")
        if not isinstance(src,str) or not src or len(src)>64:
            raise Rejected("Indica una IP o red de origen autorizada.")
        try:
            network=ipaddress.ip_network(src,strict=False)
        except ValueError:
            raise Rejected("IP o red de origen inválida.")
        if network.prefixlen < (24 if network.version==4 else 64):
            raise Rejected("Usa una IP individual o una red máxima /24 IPv4 o /64 IPv6.")
        ok,out=run(["/usr/sbin/ufw","allow","from",str(network),"to","any","port",str(port),"proto",proto],timeout=30)
        return message(ok,(out+"\nNo se activó UFW ni se modificó el firewall del proveedor."))
    if action in {"service.start","service.stop","service.restart","service.logs"}:
        exact(req,("unit",))
        unit=req.get("unit")
        if not isinstance(unit,str) or unit not in UNITS:
            raise Rejected("Servicio no administrado.")
        if action=="service.logs":
            return message(*run(["/usr/bin/journalctl","-u",unit,"-n","30","--no-pager"],timeout=15))
        if not run(["/usr/bin/systemctl","cat",unit],timeout=5)[0]:
            raise Rejected("Servicio no instalado.")
        verbs={"service.start":["enable","--now"],"service.stop":["disable","--now"],"service.restart":["restart"]}
        return message(*run(["/usr/bin/systemctl",*verbs[action],unit],timeout=90))
    if action in MODULES:
        exact(req,())
        return message(*module(*MODULES[action]))
    if action == "ssl.stop":
        exact(req,())
        return message(*module("ssl",data="3\n"))
    raise Rejected("Acción no autorizada.")

def handle(conn, action_lock, slots):
    try:
        with conn:
            try:
                conn.settimeout(5)
                data=bytearray()
                while b"\n" not in data and len(data)<=MAX_REQUEST:
                    part=conn.recv(min(4096,MAX_REQUEST+1-len(data)))
                    if not part:
                        break
                    data.extend(part)
                if len(data)>MAX_REQUEST or not data.endswith(b"\n") or data.count(b"\n")!=1:
                    raise Rejected("Solicitud demasiado grande o incompleta.")
                req=json.loads(data)
                if not action_lock.acquire(blocking=False):
                    raise Rejected("Otra operación de administración está activa.")
                try:
                    # Reject a disconnected peer before running a mutation.
                    conn.setblocking(False)
                    try:
                        if conn.recv(1,socket.MSG_PEEK)==b"":
                            return
                    except BlockingIOError:
                        pass
                    finally:
                        conn.settimeout(5)
                    action=req.get("action") if isinstance(req,dict) else None
                    result=dispatch(req)
                    print("KRAKER action",action if action in READ_ACTIONS or action in MODULES or action in {
                        "users.create","users.delete","ports.allow","service.start","service.stop","service.restart","ssl.stop"
                    } else "rejected","ok" if result.get("ok") else "failed",flush=True)
                finally:
                    action_lock.release()
            except (Rejected,ValueError,UnicodeError) as e:
                result=message(False,str(e) if isinstance(e,Rejected) else "Solicitud inválida.")
            except Exception:
                result=message(False,"Error interno del administrador; revisa el estado.")
            try:
                payload=json.dumps(result,ensure_ascii=False).encode()
                if len(payload)>MAX_REPLY:
                    payload=b'{"ok":false,"message":"Respuesta demasiado grande."}'
                conn.sendall(payload+b"\n")
            except OSError:
                pass
    finally:
        slots.release()


def serve():
    if os.geteuid()!=0 or os.environ.get("LISTEN_PID")!=str(os.getpid()) or os.environ.get("LISTEN_FDS")!="1":
        sys.exit("Solo se admite activación por socket systemd, como root.")
    listener=socket.socket(fileno=3)
    if listener.family != socket.AF_UNIX:
        sys.exit("Socket no válido.")
    action_lock=threading.Lock()
    slots=threading.BoundedSemaphore(8)
    while True:
        conn,_=listener.accept()
        if not slots.acquire(blocking=False):
            with conn:
                try:
                    conn.settimeout(1)
                    conn.sendall(b'{"ok":false,"message":"Administrador ocupado."}\n')
                except OSError:
                    pass
            continue
        threading.Thread(target=handle,args=(conn,action_lock,slots),daemon=True).start()

if __name__=="__main__":
    serve()
