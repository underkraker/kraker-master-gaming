#!/usr/bin/env bash
# Private web dashboard for an already-installed KRAKER v3.3/Blood VPS.
set -euo pipefail
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
src=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
app=/opt/kraker-web
config=/etc/kraker-web
data=/var/lib/kraker-web-data
units=/etc/systemd/system
binary=/opt/kraker/kraker-blood
die(){ echo "ERROR: $*" >&2; exit 1; }
[[ $# -eq 0 || ${1:-} == --check ]] || die "Uso: bash install-web.sh [--check]"
for f in app.py snapshot.py index.html style.css app.js; do [[ -f "$src/$f" && ! -L "$src/$f" ]] || die "Falta $f"; done
python3 - "$src" <<'PY'
import ast, pathlib, sys
for name in ("app.py","snapshot.py"):
    ast.parse((pathlib.Path(sys.argv[1])/name).read_text())
PY
[[ ${1:-} != --check ]] || { echo "Sintaxis Python comprobada; no se modificó la VPS."; exit 0; }
(( EUID == 0 )) || die "Ejecuta como root."
[[ -x "$binary" && -f "$binary" && ! -L "$binary" ]] || die "Falta Blood instalado en /opt/kraker/kraker-blood."
[[ -d /etc/kraker && -f /opt/kraker/menu.sh ]] || die "Falta el panel de terminal."
exec 9>/etc/kraker/install.lock
flock -n 9 || die "Otra instalación está activa."
for p in "$app" "$config" "$data" "$units/kraker-web.service" "$units/kraker-web-snapshot.service" "$units/kraker-web-snapshot.timer"; do
    [[ ! -e "$p" && ! -L "$p" ]] || die "Ya existe $p; no se sobrescribe."
done
for unit in kraker-web.service kraker-web-snapshot.service kraker-web-snapshot.timer; do
    if systemctl cat "$unit" >/dev/null 2>&1; then die "Ya existe la unidad $unit."; fi
done
listeners=$(ss -Hlt 'sport = :8787') || die "No se pudo comprobar el puerto 8787."
[[ -z "$listeners" ]] || die "Puerto 8787 en uso. No se detendrá ningún servicio."
if ! /usr/bin/python3 -c 'import fastapi, uvicorn' 2>/dev/null; then
    apt-get update
    DEBIAN_FRONTEND=noninteractive apt-get install -y python3-fastapi python3-uvicorn
fi
# All paths were checked not to exist; cleanup can only remove our new files.
created=0
rollback() {
    local rc=$?
    if (( rc != 0 && created )); then
        systemctl disable --now kraker-web.service kraker-web-snapshot.timer >/dev/null 2>&1 || :
        systemctl stop kraker-web-snapshot.service >/dev/null 2>&1 || :
        rm -f -- "$units/kraker-web.service" "$units/kraker-web-snapshot.service" "$units/kraker-web-snapshot.timer"
        rm -rf -- "$app" "$config" "$data"
        systemctl daemon-reload || :
        echo "Se retiraron los archivos nuevos del panel web. No se modificó el panel de terminal." >&2
    fi
}
trap rollback EXIT
created=1
install -d -m 755 "$app" "$data"
install -d -m 700 "$config"
for f in app.py snapshot.py index.html style.css app.js; do install -m 644 "$src/$f" "$app/$f"; done
install -m 755 "$binary" "$app/kraker-blood"
python3 -c 'import secrets; print(secrets.token_urlsafe(36))' > "$config/password"
chmod 600 "$config/password"
cat > "$units/kraker-web.service" <<'UNIT'
[Unit]
Description=KRAKER private dashboard (SSH only)
After=network.target
[Service]
Type=simple
DynamicUser=yes
WorkingDirectory=/opt/kraker-web
LoadCredential=password:/etc/kraker-web/password
ExecStart=/usr/bin/python3 -m uvicorn app:app --host 127.0.0.1 --port 8787 --workers 1 --no-proxy-headers --no-access-log
Restart=on-failure
RestartSec=5
NoNewPrivileges=yes
PrivateTmp=yes
ProtectSystem=strict
ProtectHome=yes
ProtectKernelTunables=yes
ProtectKernelModules=yes
ProtectControlGroups=yes
RestrictSUIDSGID=yes
UMask=0077
[Install]
WantedBy=multi-user.target
UNIT
cat > "$units/kraker-web-snapshot.service" <<'UNIT'
[Unit]
Description=KRAKER count-only web status snapshot
[Service]
Type=oneshot
User=root
ExecStart=/usr/bin/python3 /opt/kraker-web/snapshot.py
NoNewPrivileges=yes
PrivateTmp=yes
PrivateNetwork=yes
ProtectSystem=strict
ProtectHome=yes
ProtectKernelTunables=yes
ProtectKernelModules=yes
ProtectControlGroups=yes
ReadWritePaths=/var/lib/kraker-web-data
UMask=0077
UNIT
cat > "$units/kraker-web-snapshot.timer" <<'UNIT'
[Unit]
Description=Update KRAKER web user count
[Timer]
OnBootSec=15s
OnUnitActiveSec=60s
AccuracySec=5s
[Install]
WantedBy=timers.target
UNIT
if [[ -f /etc/systemd/system/kraker-web-control.socket ]] && getent group kraker-web-control >/dev/null; then
    sed -i '/^DynamicUser=yes/a SupplementaryGroups=kraker-web-control' "$units/kraker-web.service"
fi
chmod 644 "$units/kraker-web.service" "$units/kraker-web-snapshot.service" "$units/kraker-web-snapshot.timer"
systemctl daemon-reload
systemctl start kraker-web-snapshot.service
systemctl enable --now kraker-web-snapshot.timer kraker-web.service
ready=0
for _ in {1..15}; do
    code=$(curl --noproxy '*' -s -o /dev/null -w '%{http_code}' --connect-timeout 2 http://127.0.0.1:8787/ || :)
    if [[ "$code" == 401 ]] && systemctl is-active --quiet kraker-web.service; then ready=1; break; fi
    sleep 1
done
(( ready )) || die "La comprobación HTTP del panel falló."
echo "Panel privado disponible en http://127.0.0.1:8787"
echo "Usuario: admin"
echo "Contraseña inicial (guárdala de forma privada):"
cat "$config/password"
echo "No publiques el puerto 8787. Abre un túnel SSH desde tu PC."
