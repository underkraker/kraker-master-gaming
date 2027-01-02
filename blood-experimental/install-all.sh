#!/usr/bin/env bash
# Unified KRAKER install for Ubuntu 24.04 amd64. Existing services preserved.
set -euo pipefail
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
src=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
base="$src/../install.sh"
target=/opt/kraker
original=a8342ab4ea260d5680b89f4219d5c56c64820006fdbe8a883e1a6d22a675cd21
old_blood=c6437279b01294c9f35aceb34562064cb32a80d983e493fcc751b4fd424c3ef0
pro=42e7dca12b232111b6d8a2606d5d8c0f2add7f233586084e1b1e0317e04d7157
dashboard=a1742b600dcaceaf74d6da25b9f398f8d4288d0a266276337d0cd274ff006bc3
die(){ echo "ERROR: $*" >&2; exit 1; }
hash(){ sha256sum -- "$1" | cut -d ' ' -f 1; }
mode=private; public=''; client=''
case "${1:-}" in
    '') ;;
    --check) [[ $# == 1 ]] || die "Argumentos inválidos."; mode=check ;;
    --direct) [[ $# -ge 2 && $# -le 3 ]] || die "Uso: bash install-all.sh --direct IP_VPS [IP_CLIENTE]"; mode=direct; public=$2; client=${3:-} ;;
    *) die "Uso: bash install-all.sh [--check|--direct IP_VPS [IP_CLIENTE]]" ;;
esac
for f in "$base" "$src/toolchain.sh" "$src/build.sh" "$src/install-dashboard.sh" "$src/web/install-web.sh" "$src/web/install-direct.sh" "$src/web/admin/install-admin.sh"; do
    [[ -f "$f" && ! -L "$f" ]] || die "Falta $f; descarga el repositorio completo."
    bash -n "$f"
done
[[ $(hash "$base") == c05bbb482b218030992943cbebeac17e5e3029d71af4ade2183b071d0658a260 ]] || die "Instalador base no coincide."
[[ $(hash "$src/menu-dashboard.sh") == "$dashboard" ]] || die "Menú Dashboard no coincide."
bash "$src/web/install-web.sh" --check
bash "$src/web/admin/install-admin.sh" --check
[[ $mode != check ]] || { echo "Instalador unificado: prevalidación correcta (sin cambios)."; exit 0; }
(( EUID == 0 )) || die "Ejecuta como root."
. /etc/os-release
[[ ${ID:-} == ubuntu && ${VERSION_ID:-} == 24.04 && $(uname -m) == x86_64 ]] || die "Solo Ubuntu 24.04 LTS x86_64."
if [[ $mode == direct ]]; then
    ssh_conn=${SSH_CONNECTION:-}
    client=${client:-${ssh_conn%% *}}
    python3 - "$public" "$client" <<'PY'
import sys, ipaddress
try:
    for value in sys.argv[1:]:
        if not ipaddress.IPv4Address(value).is_global:
            raise ValueError()
except ValueError:
    sys.exit("IP de VPS o cliente inválida; utiliza IPv4 pública. Conecta por SSH desde tu Wi-Fi.")
PY
fi

if [[ -e "$target" || -L "$target" ]]; then
    [[ -d "$target" && ! -L "$target" && -f "$target/menu.sh" && ! -L "$target/menu.sh" ]] || die "Instalación existente desconocida."
    current=$(hash "$target/menu.sh")
    case $current in "$original"|"$old_blood"|"$pro"|"$dashboard") ;; *) die "Menú personalizado: no se sobrescribe." ;; esac
    echo "Panel existente reconocido; se conservan los servicios."
else
    apt-get update
    DEBIAN_FRONTEND=noninteractive apt-get install -y curl python3 openssl iproute2
    bash "$base" --provision
fi

if [[ -f "$target/menu.sh" && $(hash "$target/menu.sh") == "$dashboard" && -x "$target/kraker-blood" && ! -L "$target/kraker-blood" ]]; then
    echo "Dashboard y Blood existentes; no se recompilan."
else
    if [[ ! -x "$src/kraker-blood" ]]; then
        if [[ -x "$target/kraker-blood" && ! -L "$target/kraker-blood" ]]; then
            install -m 755 "$target/kraker-blood" "$src/kraker-blood"
        else
            if ! command -v clang-19 >/dev/null; then
                apt-get update
                DEBIAN_FRONTEND=noninteractive apt-get install -y clang-19 build-essential
            fi
            if [[ ! -x "$src/.blood-toolchain/blood" ]]; then bash "$src/toolchain.sh"; fi
            (cd "$src"; BLOOD_CC=clang-19 BLOOD_BIN=./.blood-toolchain/blood bash build.sh)
        fi
    fi
    bash "$src/install-dashboard.sh"
fi
if [[ -d /opt/kraker-web && -f /etc/kraker-web/password ]]; then
    systemctl is-active --quiet kraker-web.service || systemctl start kraker-web.service
    systemctl is-active --quiet kraker-web-snapshot.timer || systemctl start kraker-web-snapshot.timer
    code=$(curl --noproxy '*' -s -o /dev/null -w '%{http_code}' --max-time 5 http://127.0.0.1:8787/ || :)
    [[ $code == 401 ]] || die "Web privado existente no respondió como se esperaba."
    echo "Panel web privado existente; contraseña conservada."
else
    bash "$src/web/install-web.sh"
fi
if [[ $mode == direct ]]; then
    if [[ -f /etc/kraker-web-direct/access.conf ]]; then
        existing=$(sed -n 's/^KRAKER_DIRECT_IP=//p' /etc/kraker-web-direct/access.conf)
        [[ $existing == "$public" ]] || die "HTTPS ya configurado con otra IP de servidor."
        bash "$src/web/install-direct.sh" --refresh-ip "$client"
    else
        bash "$src/web/install-direct.sh" "$public" "$client"
    fi
fi
if [[ -f /etc/systemd/system/kraker-web-control.socket && -f /opt/kraker-web-admin/broker.py ]]; then
    systemctl is-active --quiet kraker-web-control.socket || systemctl start kraker-web-control.socket
    echo "Administrador web ya instalado."
else
    bash "$src/web/admin/install-admin.sh"
fi
echo "Terminal: kraker"
echo "Web privado: http://127.0.0.1:8787 (SSH)"
if [[ $mode == direct ]]; then
    echo "Web HTTPS: https://$public:8443 (instala primero la CA pública)"
    echo "CA pública: cat /etc/kraker-web-direct/ca.crt"
fi
echo "Contraseña web: cat /etc/kraker-web/password (no compartir)"
