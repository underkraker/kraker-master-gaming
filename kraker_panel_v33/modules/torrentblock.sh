#!/bin/bash
source "$(dirname "$(readlink -f "$0")")/../lib/common.sh"
check_root
msg_header "Diagnóstico P2P"
echo "El filtro FORWARD de v3.1 no cubre conexiones originadas por túneles locales."
echo "No se aplican ni borran reglas globales; revisa tu política de salida con el administrador."
if command -v iptables >/dev/null; then iptables -S FORWARD; fi
