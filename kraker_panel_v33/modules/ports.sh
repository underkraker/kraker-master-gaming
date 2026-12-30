#!/bin/bash
source "$(dirname "$(readlink -f "$0")")/../lib/common.sh"
check_root
msg_header "Firewall UFW"
# BadVPN es local; no publicar puertos de relay ni UDP sin servicio.
mapfile -t ssh < <(ssh_ports | sort -nu)
if [[ ${1:-} == --apply ]]; then
    install_deps ufw && persist_ports tcp "${ssh[@]}" 80 143 442 443
    exit $?
fi
list_listening
echo "SSH detectado/reservado: ${ssh[*]}"
echo "Solo se añadirán reglas UFW para SSH y TLS. No se activa UFW ni se toca iptables directamente."
read -r -p "¿Guardar reglas? [s/N] " ans || exit 0
[[ ${ans,,} == s ]] || exit 0
install_deps ufw && persist_ports tcp "${ssh[@]}" 80 143 442 443
