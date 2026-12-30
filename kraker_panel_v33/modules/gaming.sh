#!/bin/bash
source "$(dirname "$(readlink -f "$0")")/../lib/common.sh"
check_root
dir=$(dirname "$(readlink -f "$0")")
msg_header "GAMING · diagnóstico no destructivo"
echo "Estado TCP/BBR y colas:"
bash "$dir/net_tune.sh" --status
echo
echo "Carga / memoria:"
uptime
free -m
echo
echo "Estado de sockets:"
ss -s
for item in "dropbear 80" "dropbear 143" "dropbear 442" "kraker-gateway 443" "kraker-ssl 443" "kraker-udp 7100" "kraker-udp 7200" "kraker-udp 7300"; do
    read -r unit port <<<"$item"
    if unit_port "$unit" "$port"; then ok "$unit TCP $port"; else info "$unit TCP $port no confirmado"; fi
done
echo "Prueba local UDP (no mide ping al juego):"
bash "$dir/badvpn.sh" --benchmark
