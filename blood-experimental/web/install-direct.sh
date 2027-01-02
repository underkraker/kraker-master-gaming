#!/usr/bin/env bash
# Direct HTTPS for the admin's current public IPv4. Private CA; no changes
# to gaming or SSH ports. Requires the already-installed private web.
set -euo pipefail
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
src=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
app=/opt/kraker-web-direct
config=/etc/kraker-web-direct
unit=/etc/systemd/system/kraker-web-https.service
password=/etc/kraker-web/password
binary=/opt/kraker/kraker-blood
die(){ echo "ERROR: $*" >&2; exit 1; }
valid_ip() {
    python3 - "$1" <<'PY'
import ipaddress, sys
try:
    ip = ipaddress.IPv4Address(sys.argv[1])
    if not ip.is_global:
        sys.exit(1)
    print(ip)
except ValueError:
    sys.exit(1)
PY
}
[[ $# -ge 1 && $# -le 2 ]] || die "Uso: bash install-direct.sh IP_VPS [IP_CLIENTE] | --refresh-ip [IP_CLIENTE]"
(( EUID == 0 )) || die "Ejecuta como root."
ssh_conn=${SSH_CONNECTION:-}
client=${2:-${ssh_conn%% *}}
[[ -n $client ]] || die "Conecta por SSH desde tu Wi-Fi o indica tu IP pública como segundo argumento."
client=$(valid_ip "$client") || die "La IP del cliente debe ser una IPv4 pública válida."
[[ -d /etc/kraker ]] || die "Falta KRAKER."
exec 9>/etc/kraker/install.lock
flock -n 9 || die "Otra instalación está activa."
ufw_allow() {
    if command -v ufw >/dev/null 2>&1 && LC_ALL=C ufw status | grep -q '^Status: active'; then
        # An explicit direct-access installation adds only this client's IPv4.
        ufw allow from "$client" to any port 8443 proto tcp comment 'KRAKER web HTTPS'
    fi
}
write_access() {
    local tmp
    tmp=$(mktemp "$config/.access.XXXXXXXX")
    printf 'KRAKER_DIRECT_IP=%s\nKRAKER_ALLOWED_IP=%s\n' "$public" "$client" > "$tmp"
    chmod 600 "$tmp"
    mv -T -- "$tmp" "$config/access.conf"
}
if [[ $1 == --refresh-ip ]]; then
    [[ -f "$config/access.conf" && ! -L "$config/access.conf" && -f "$unit" ]] || die "Falta la instalación HTTPS."
    public=$(sed -n 's/^KRAKER_DIRECT_IP=//p' "$config/access.conf")
    public=$(valid_ip "$public") || die "Configuración anterior inválida."
    ufw_allow
    write_access
    systemctl restart kraker-web-https.service
    systemctl is-active --quiet kraker-web-https.service || die "Revisa el estado del panel HTTPS."
    echo "Nueva IP permitida: $client. URL: https://$public:8443"
    exit 0
fi
public=$(valid_ip "$1") || die "Indica la IPv4 pública de la VPS."
[[ -x "$binary" && -f "$password" && ! -L "$password" ]] || die "Instala primero el panel privado y Blood."
[[ -d /var/lib/kraker-web-data ]] || die "Falta el snapshot del panel web."
for f in app.py index.html style.css app.js; do [[ -f "$src/$f" && ! -L "$src/$f" ]] || die "Falta $f"; done
for p in "$app" "$config" "$unit"; do [[ ! -e "$p" && ! -L "$p" ]] || die "Ya existe $p; usa --refresh-ip si solo cambió el cliente."; done
if systemctl cat kraker-web-https.service >/dev/null 2>&1; then die "Ya existe la unidad HTTPS."; fi
listeners=$(ss -Hlt 'sport = :8443') || die "No se pudo comprobar el puerto 8443."
[[ -z "$listeners" ]] || die "Puerto 8443 en uso. No se detendrá ningún servicio."
/usr/bin/python3 -c 'import fastapi, uvicorn' || die "Faltan dependencias del panel privado."
created=0
rollback(){
    local rc=$?
    if (( rc != 0 && created )); then
        systemctl disable --now kraker-web-https.service >/dev/null 2>&1 || :
        rm -f -- "$unit"
        rm -rf -- "$app" "$config"
        systemctl daemon-reload || :
        echo "Se retiró solo la instalación HTTPS nueva." >&2
    fi
}
trap rollback EXIT
created=1
install -d -m 755 "$app"
install -d -m 700 "$config"
for f in app.py index.html style.css app.js; do install -m 644 "$src/$f" "$app/$f"; done
install -m 755 "$binary" "$app/kraker-blood"
write_access
# Private per-install CA. Its public certificate is transferable; its key
# stays root-only on VPS. The leaf is valid for the exact public IP.
openssl req -x509 -newkey rsa:3072 -sha256 -nodes -days 1825 \
    -subj "/CN=KRAKER Admin CA $public" \
    -addext 'basicConstraints=critical,CA:TRUE,pathlen:0' \
    -addext 'keyUsage=critical,keyCertSign,cRLSign' \
    -keyout "$config/ca.key" -out "$config/ca.crt" >/dev/null 2>&1
openssl req -new -newkey rsa:2048 -nodes -sha256 -subj "/CN=$public" \
    -keyout "$config/tls.key" -out "$config/tls.csr" >/dev/null 2>&1
cat > "$config/leaf.ext" <<EXT
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=IP:$public
EXT
openssl x509 -req -in "$config/tls.csr" -CA "$config/ca.crt" -CAkey "$config/ca.key" \
    -CAcreateserial -days 365 -sha256 -extfile "$config/leaf.ext" -out "$config/tls.crt" >/dev/null 2>&1
openssl verify -CAfile "$config/ca.crt" -verify_ip "$public" "$config/tls.crt"
chmod 600 "$config"/{ca.key,tls.key,access.conf}
cat > "$unit" <<'UNIT'
[Unit]
Description=KRAKER restricted direct HTTPS dashboard
After=network.target
[Service]
Type=simple
DynamicUser=yes
WorkingDirectory=/opt/kraker-web-direct
EnvironmentFile=/etc/kraker-web-direct/access.conf
LoadCredential=password:/etc/kraker-web/password
LoadCredential=tls.key:/etc/kraker-web-direct/tls.key
LoadCredential=tls.crt:/etc/kraker-web-direct/tls.crt
ExecStart=/usr/bin/python3 -m uvicorn app:app --host 0.0.0.0 --port 8443 --workers 1 --no-proxy-headers --no-access-log --ssl-keyfile %d/tls.key --ssl-certfile %d/tls.crt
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
if [[ -f /etc/systemd/system/kraker-web-control.socket ]] && getent group kraker-web-control >/dev/null; then
    sed -i '/^DynamicUser=yes/a SupplementaryGroups=kraker-web-control' "$unit"
fi
chmod 644 "$unit"
systemctl daemon-reload
systemctl enable --now kraker-web-https.service
ready=0
for _ in {1..15}; do
    # A local source is intentionally forbidden. Expected 403 validates TLS.
    code=$(curl --noproxy '*' --cacert "$config/ca.crt" --resolve "$public:8443:127.0.0.1" \
        --connect-timeout 2 --max-time 3 -s -o /dev/null -w '%{http_code}' "https://$public:8443/" || :)
    if [[ $code == 403 ]] && systemctl is-active --quiet kraker-web-https.service; then ready=1; break; fi
    sleep 1
done
(( ready )) || die "Falló la comprobación HTTPS local."
ufw_allow
echo "HTTPS: https://$public:8443"
echo "IP cliente autorizada: $client"
echo "Usuario: admin (misma contraseña del panel privado)."
echo "Certificado CA público: $config/ca.crt"
openssl x509 -in "$config/ca.crt" -noout -fingerprint -sha256
echo "Instala el certificado CA público en tu dispositivo por un canal SSH confiable."
echo "NO compartas ca.key, tls.key ni password. No ignores advertencias TLS."
