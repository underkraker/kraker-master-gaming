#!/bin/bash
source "$(dirname "$(readlink -f "$0")")/../lib/common.sh"
check_root
dir=$(dirname "$(readlink -f "$0")")
if [[ ${1:-} != --yes ]]; then
    warn "Configura servicios faltantes. Los servicios activos no se reinician automáticamente."
    read -r -p "¿Continuar? [s/N] " ans || exit 1
    [[ ${ans,,} == s ]] || exit 0
fi
if systemctl is-active --quiet dropbear; then
    for p in 80 143 442; do unit_port dropbear "$p" || { err "Dropbear activo pero incompleto; revisión manual."; exit 1; }; done
    ok "Dropbear ya activo, conservado"
else
    bash "$dir/dropbear.sh" --yes || exit 1
fi
if systemctl is-active --quiet kraker-gateway || systemctl is-active --quiet kraker-ssl; then
    unit_port kraker-gateway 443 || unit_port kraker-ssl 443 || { err "TLS activo pero sin puerto propio"; exit 1; }
    ok "TLS existente conservado"
else
    bash "$dir/ssl.sh" --auto-python || exit 1
fi
if systemctl is-active --quiet kraker-udp; then
    bash "$dir/badvpn.sh" --check || { err "BadVPN activo pero falló prueba; no se reinicia"; exit 1; }
    ok "BadVPN existente conservado"
else
    bash "$dir/badvpn.sh" --yes || exit 1
fi
bash "$dir/net_tune.sh" || { rc=$?; (( rc == 2 )) || exit "$rc"; }
if ! systemctl is-active --quiet kraker-watchdog.timer; then
    bash "$dir/watchdog.sh" --install || exit 1
fi
ok "Servicios obligatorios comprobados; los activos se conservaron."
