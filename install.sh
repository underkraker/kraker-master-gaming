#!/bin/bash
# KRAKER MASTER v3.3 GAMING: descarga HTTPS fija y verificación SHA256.
set -euo pipefail
umask 077
for arg in "$@"; do
    case "$arg" in
        --check|--panel-only|--provision|--yes|-y) ;;
        *) printf 'Opción inválida: %s\n' "$arg" >&2; exit 2 ;;
    esac
done
for cmd in curl base64 sha256sum tar bash python3; do
    command -v "$cmd" >/dev/null || { echo "Falta $cmd" >&2; exit 1; }
done
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
url='https://raw.githubusercontent.com/underkraker/kraker-master-gaming/1e88c42a5a8d9937b2ac7475633b494085433b47/kraker_panel.tar.gz.b64'
curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' --max-time 120 "$url" -o "$tmp/panel.b64"
base64 --decode "$tmp/panel.b64" > "$tmp/panel.tar.gz"
printf '%s  %s\n' '64cc3cbcd1a12306447575bc9deb13520be8b375442e9d2d4efe54f242449640' "$tmp/panel.tar.gz" | sha256sum -c -
tar -xzf "$tmp/panel.tar.gz" -C "$tmp"
bash "$tmp/kraker_panel_v33/install.sh" --yes "$@"
