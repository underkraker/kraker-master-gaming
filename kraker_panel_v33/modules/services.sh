#!/bin/bash
# ============================================================================
#  KRAKER v3.3 GAMING - GESTOR DE SERVICIOS   (corregido)
#  ---------------------------------------------------------------------------
#  El original usaba `fuser -k 443/tcp 80/tcp` y `pkill -9 -f "$service"` para
#  detener un servicio, matando OTROS protocolos que compartían esos puertos.
#  Eso es exactamente lo que hacía que "se cerraran puertos que no tocabas".
#  AHORA solo se usa systemctl, y el estado se lee con ss (puerto real).
# ============================================================================

SOURCE_DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
[[ -f "$SOURCE_DIR/../lib/common.sh" ]] && source "$SOURCE_DIR/../lib/common.sh"

SERVICES=("dropbear" "kraker-ssl" "kraker-gateway" "kraker-udp")
LABELS=("Dropbear SSH (80/143/442)" "SSL Gateway (Stunnel 443)" "SSL Gateway (Python 443)" "BadVPN UDP Gaming (7100-7300)")
PORTS=("80 143 442" "443" "443" "7100 7200 7300")

svc_state() {
    local unit=$1 ports=$2
    local st listening=""
    if systemctl cat "$unit" >/dev/null 2>&1; then
        st=$(systemctl is-active "$unit" 2>/dev/null)
    else
        st="no-existe"
    fi
    local p
    for p in $ports; do unit_port "$unit" "$p" && listening+="$p "; done
    case "$st" in
        active)    echo -e "${GREEN}[ACTIVO]${NC} ${GRAY}puertos: ${listening:-ninguno}${NC}" ;;
        failed)    echo -e "${RED}[FALLÓ]${NC} ${GRAY}${listening:+puertos: $listening}${NC}" ;;
        no-existe) echo -e "${GRAY}[no instalado]${NC}" ;;
        *)         echo -e "${YELLOW}[$st]${NC} ${GRAY}${listening:+puertos: $listening}${NC}" ;;
    esac
}

manage() {
    local unit=$1 label=$2 ports=$3
    while true; do
        msg_header "SERVICIO: $label"
        echo -e "  Estado: $(svc_state "$unit" "$ports")"
        echo -e "${BARRA}"
        echo -e "  ${YELLOW}[1]${NC} Iniciar   ${YELLOW}[2]${NC} Detener   ${YELLOW}[3]${NC} Reiniciar"
        echo -e "  ${YELLOW}[4]${NC} Ver logs  ${YELLOW}[00]${NC} Volver"
        echo -e "${BARRA}"
        echo -e "  Acción: \c"; read -r c || return 0
        case $c in
            1) systemctl enable --now "$unit" 2>&1 | sed 's/^/    /'; sleep 1; echo -e "  -> $(svc_state "$unit" "$ports")"; pause_enter ;;
            2) systemctl disable --now "$unit" && ok "Detenido y deshabilitado (watchdog no lo reactivará)" || err "No se pudo detener"; sleep 1 ;;
            3) systemctl restart "$unit" 2>&1 | sed 's/^/    /'; sleep 1; echo -e "  -> $(svc_state "$unit" "$ports")"; pause_enter ;;
            4) journalctl -u "$unit" -n 20 --no-pager 2>/dev/null | sed 's/^/    /'; pause_enter ;;
            0|00|volver|regresar) return 0 ;;
        esac
    done
}

main() {
    check_root
    while true; do
        msg_header "GESTOR DE SERVICIOS (v3.3 GAMING)"
        local i
        for i in "${!SERVICES[@]}"; do
            printf "  ${YELLOW}[%02d]${NC} %-32s %b\n" $((i+1)) "${LABELS[$i]}" "$(svc_state "${SERVICES[$i]}" "${PORTS[$i]}")"
        done
        echo -e "${BARRA}"
        echo -e "  ${YELLOW}[00]${NC} Volver"
        echo -e "  Opción: \c"; read -r o || return 1
        case "$o" in 0|00|volver|regresar) return 0 ;; esac
        [[ "$o" =~ ^0?[1-4]$ ]] || continue
        local idx=$((o-1))
        if (( idx >= 0 && idx < ${#SERVICES[@]} )); then
            manage "${SERVICES[$idx]}" "${LABELS[$idx]}" "${PORTS[$idx]}"
        fi
    done
}

main "$@"
exit $?
