#!/bin/bash
source "$(dirname "$(readlink -f "$0")")/../lib/common.sh"
check_root
# Generación local; no modifica nginx ni firewall ni publica scripts root por HTTP.
root=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
if [[ ${1:-} == --remove ]]; then
    echo "No se borran webs existentes; retira manualmente la publicación anterior."
    exit 0
fi
out=$(mktemp -d /root/kraker-dist.XXXXXXXX) || exit 1
stage=$(mktemp -d) || exit 1
trap 'rm -rf -- "$stage"' EXIT
mkdir "$stage/kraker_panel_v33"
cp -a "$root"/{install.sh,menu.sh,lib,modules,tests,README.md,AUDITORIA.md} "$stage/kraker_panel_v33/" || exit 1
tar -czf "$out/kraker_panel.tar.gz" -C "$stage" kraker_panel_v33 || exit 1
(cd "$out" && sha256sum kraker_panel.tar.gz > SHA256SUMS) || exit 1
echo "Paquete local: $out"
echo "Distribuye por SSH/SFTP o HTTPS; confirma SHA256 por canal independiente."
