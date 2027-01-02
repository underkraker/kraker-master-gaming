#!/usr/bin/env bash
# Adds the named root socket broker and web UI to existing KRAKER web installs.
set -euo pipefail
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
src=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
web=$(dirname "$src")
admin=/opt/kraker-web-admin
units=/etc/systemd/system
group=kraker-web-control
die(){ echo "ERROR: $*" >&2; exit 1; }
[[ $# -eq 0 || ${1:-} == --check ]] || die "Uso: bash install-admin.sh [--check]"
for f in app.py index.html style.css app.js; do [[ -f "$web/$f" && ! -L "$web/$f" ]] || die "Falta $f"; done
[[ -f "$src/broker.py" && ! -L "$src/broker.py" ]] || die "Falta broker.py."
python3 - "$web" "$src" <<'PY'
import ast,pathlib,sys
for p in (pathlib.Path(sys.argv[1])/"app.py",pathlib.Path(sys.argv[2])/"broker.py"):
    ast.parse(p.read_text())
PY
[[ ${1:-} != --check ]] || { echo "Código Python comprobado; sin cambios."; exit 0; }
(( EUID == 0 )) || die "Ejecuta como root."
[[ -d /opt/kraker && -f /opt/kraker/modules/users.sh && -d /etc/kraker ]] || die "Falta el panel de terminal."
exec 9>/etc/kraker/install.lock
flock -n 9 || die "Otra instalación de KRAKER está activa."
for p in "$admin" "$units/kraker-web-control.socket" "$units/kraker-web-control.service" /run/kraker-web-control.sock; do
    [[ ! -e "$p" && ! -L "$p" ]] || die "Ya existe $p; no se sobrescribe."
done
if getent group "$group" >/dev/null; then die "Ya existe el grupo $group; revisa antes de continuar."; fi
declare -a targets=() services=() was_active=()
for pair in '/opt/kraker-web:kraker-web.service' '/opt/kraker-web-direct:kraker-web-https.service'; do
    dest=${pair%:*}; service=${pair#*:}
    [[ -d "$dest" && ! -L "$dest" ]] || continue
    systemctl cat "$service" >/dev/null 2>&1 || die "Falta la unidad $service"
    for f in app.py index.html style.css app.js; do [[ -f "$dest/$f" && ! -L "$dest/$f" ]] || die "Archivo instalado incompleto: $dest/$f"; done
    [[ ! -e "$units/$service.d/90-kraker-admin.conf" && ! -L "$units/$service.d/90-kraker-admin.conf" ]] || die "Drop-in existente."
    targets+=("$dest"); services+=("$service")
    if systemctl is-active --quiet "$service"; then was_active+=(1); else was_active+=(0); fi
done
(( ${#targets[@]} > 0 )) || die "Primero instala el panel web."
backup=$(mktemp -d /opt/kraker-web-before-admin.XXXXXXXX)
created=0
rollback(){
    rc=$?
    if ((rc!=0 && created)); then
        systemctl disable --now kraker-web-control.socket >/dev/null 2>&1 || :
        systemctl stop kraker-web-control.service >/dev/null 2>&1 || :
        for i in "${!targets[@]}"; do
            service=${services[i]}
            for f in app.py index.html style.css app.js; do
                [[ ! -f "$backup/$i/$f" ]] || install -m 644 "$backup/$i/$f" "${targets[i]}/$f"
            done
            rm -f -- "$units/$service.d/90-kraker-admin.conf"
        done
        rm -f -- "$units/kraker-web-control.socket" "$units/kraker-web-control.service"
        rm -rf -- "$admin"
        systemctl daemon-reload || :
        for i in "${!services[@]}"; do
            ((was_active[i]==0)) || systemctl restart "${services[i]}" || :
        done
        groupdel "$group" >/dev/null 2>&1 || :
        echo "Actualización revertida. Copia de respaldo: $backup" >&2
    fi
}
trap rollback EXIT
created=1
groupadd --system "$group"
install -d -m 755 "$admin"
install -m 644 "$src/broker.py" "$admin/broker.py"
for i in "${!targets[@]}"; do
    dest=${targets[i]}; service=${services[i]}
    install -d -m 700 "$backup/$i"
    for f in app.py index.html style.css app.js; do cp -a "$dest/$f" "$backup/$i/"; done
    install -d -m 755 "$units/$service.d"
    printf '[Service]\nSupplementaryGroups=%s\n' "$group" > "$units/$service.d/90-kraker-admin.conf"
    chmod 644 "$units/$service.d/90-kraker-admin.conf"
done
cat > "$units/kraker-web-control.socket" <<'UNIT'
[Unit]
Description=KRAKER authorized administration socket
[Socket]
ListenStream=/run/kraker-web-control.sock
SocketMode=0660
SocketUser=root
SocketGroup=kraker-web-control
RemoveOnStop=yes
[Install]
WantedBy=sockets.target
UNIT
cat > "$units/kraker-web-control.service" <<'UNIT'
[Unit]
Description=KRAKER allowlisted administrative operations
Requires=kraker-web-control.socket
[Service]
Type=simple
User=root
ExecStart=/usr/bin/python3 /opt/kraker-web-admin/broker.py
NoNewPrivileges=yes
UMask=0077
# This narrowly scoped broker invokes system administration modules; it has
# no TCP listener and accepts only the dedicated local socket group.
UNIT
chmod 644 "$units/kraker-web-control.socket" "$units/kraker-web-control.service"
systemctl daemon-reload
systemctl enable --now kraker-web-control.socket
[[ -S /run/kraker-web-control.sock ]] || die "No se creó el socket."
# Strict read-only test through the actual socket; no user creation or port changes.
python3 - <<'PY'
import socket,json
with socket.socket(socket.AF_UNIX,socket.SOCK_STREAM) as s:
    s.settimeout(20)
    s.connect("/run/kraker-web-control.sock")
    s.sendall(b'{"action":"users.list"}\n')
    with s.makefile("rb") as f: r=json.loads(f.readline(65537))
    if not r.get("ok"): raise SystemExit("No se pudo consultar usuarios: "+str(r.get("message")))
print("Socket y consulta de usuarios comprobados.")
PY
for i in "${!targets[@]}"; do
    dest=${targets[i]}; service=${services[i]}
    for f in app.py index.html style.css app.js; do
        install -m 644 "$web/$f" "$dest/.$f.new"
        mv -T -- "$dest/.$f.new" "$dest/$f"
    done
    if ((was_active[i])); then
        systemctl restart "$service"
        systemctl is-active --quiet "$service" || die "No inició $service"
    fi
done
echo "Administración web habilitada. Recarga Chrome."
echo "Respaldo de la interfaz anterior: $backup"
echo "Los servicios de juegos no se reiniciaron."
