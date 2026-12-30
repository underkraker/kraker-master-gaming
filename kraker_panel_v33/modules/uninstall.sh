#!/bin/bash
source "$(dirname "$(readlink -f "$0")")/../lib/common.sh"
check_root
warn "Se archivará el código y se desactivarán servicios propios. Se conservan usuarios, estado, firewall y Dropbear."
read -r -p "Escribe BORRAR: " ans || exit 1
[[ "$ans" == BORRAR ]] || exit 0
for u in kraker-watchdog.timer kraker-antimulti.timer kraker-watchdog.service kraker-antimulti.service kraker-gateway.service kraker-ssl.service kraker-udp.service; do
    if systemctl cat "$u" >/dev/null 2>&1; then
        systemctl disable --now "$u" || exit 1
        rm -f -- "/etc/systemd/system/$u" || exit 1
    fi
done
systemctl daemon-reload || exit 1
if [[ "$(readlink /usr/local/bin/kraker)" == /opt/kraker/menu.sh ]]; then rm -f /usr/local/bin/kraker; fi
if [[ -d /opt/kraker && ! -L /opt/kraker ]]; then
    backup=$(mktemp -d /opt/kraker-uninstalled.XXXXXXXX) || exit 1
    mv /opt/kraker "$backup/code" || exit 1
    echo "Código archivado: $backup"
fi
