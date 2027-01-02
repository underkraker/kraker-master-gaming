#!/bin/bash
# ============================================================================
#  KRAKER MASTER v3.3 GAMING - PANEL PRINCIPAL   (reescrito)
#  ---------------------------------------------------------------------------
#  SIN licencias, SIN keys, SIN telemetría, SIN bot de Telegram.
#  Todos los módulos escriben en un único lugar y no chocan entre sí.
# ============================================================================

PANEL_DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
source "$PANEL_DIR/lib/common.sh"
check_root

# ---- argumentos de línea de comandos (para cron / scripts) ----
case "${1:-}" in
    bbr)        shift; exec bash "$PANEL_DIR/modules/net_tune.sh" "$@" ;;
    badvpn)     shift; exec bash "$PANEL_DIR/modules/badvpn.sh" "$@" ;;
    dropbear)   shift; exec bash "$PANEL_DIR/modules/dropbear.sh" "$@" ;;
    puertos|ports) shift; exec bash "$PANEL_DIR/modules/ports.sh" "$@" ;;
    ssl)        shift; exec bash "$PANEL_DIR/modules/ssl.sh" "$@" ;;
    usuarios)   shift; exec bash "$PANEL_DIR/modules/users.sh" "$@" ;;
    watchdog)   shift; exec bash "$PANEL_DIR/modules/watchdog.sh" "$@" ;;
    servidor-instalacion|dist) shift; exec bash "$PANEL_DIR/modules/installdist.sh" "$@" ;;
    blood)
        shift
        if [[ ! -x "$PANEL_DIR/kraker-blood" ]]; then
            err "Blood no está instalado. Revisa el instalador experimental."
            exit 1
        fi
        if (( $# == 0 )); then set -- status; fi
        exec "$PANEL_DIR/kraker-blood" "$@" ;;
    gaming) shift; exec bash "$PANEL_DIR/modules/gaming.sh" "$@" ;;
    --clean-users) exec bash "$PANEL_DIR/modules/users.sh" --clean ;;
esac

check_root
ensure_dirs

main_menu() {
    local ip os
    ip=$(get_ip)
    os=$(get_os)
    local cpus usage ram_total ram_used ram_pct
    cpus=$(nproc)
    usage=$(awk -v c="$cpus" '{printf "%.0f", ($1/c)*100}' /proc/loadavg 2>/dev/null)
    read -r ram_total ram_used < <(free -m | awk '/Mem:/{print $2, $3}')
    ram_pct=$(( ram_total>0 ? ram_used*100/ram_total : 0 ))

    local cc available bbr_state
    cc=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)
    available=$(sysctl -n net.ipv4.tcp_available_congestion_control 2>/dev/null)
    if [[ $cc == bbr ]]; then bbr_state="${GREEN}activo${NC}"
    elif [[ " $available " == *" bbr "* ]]; then bbr_state="${YELLOW}disponible${NC} ($cc activo)"
    else bbr_state="no cargado o no disponible (${cc:-desconocido})"; fi
    msg_header "KRAKER MASTER v3.3 GAMING  /  Panel principal"
    printf '  %s  ·  %s  ·  root\n' "$os" "$ip"
    printf '  Carga por CPU: %s%%  ·  RAM: %s%%  ·  BBR: %b\n' "$usage" "$ram_pct" "$bbr_state"
    echo -e "  ${CYAN}CONEXIONES${NC}"
    echo "  [01] Instalación rápida      [03] SSL / HTTP heredado y WebSocket /ws"
    echo "  [06] BadVPN / UDP            [07] Dropbear SSH"
    echo "  [09] Puertos y firewall      [12] Servicios"
    echo
    echo -e "  ${CYAN}USUARIOS Y PROTECCIÓN${NC}"
    echo "  [08] Usuarios                [02] Fail2Ban"
    echo "  [04] Diagnóstico de TTY         [05] Diagnóstico P2P"
    echo
    echo -e "  ${CYAN}MANTENIMIENTO${NC}"
    echo "  [10] Configurar BBR           [14] Consultar BBR"
    echo "  [11] Watchdog                 [15] Revertir ajuste de red"
    echo "  [13] Diagnóstico              [17] Preparar paquete"
    echo "  [18] Diagnóstico Gaming       [19] Diagnóstico Blood (nativo)"
    echo -e "  ${RED}[16] Desinstalar${NC}"
    echo -e "${BARRA}"
    echo "  [00] Inicio / actualizar      [q] Salir"
    printf '  Elige una opción: '
    read -r opt || return 1

    case $opt in
        01|1)  bash "$PANEL_DIR/modules/quickstart.sh" ;;
        02|2)  bash "$PANEL_DIR/modules/security.sh" ;;
        03|3)  bash "$PANEL_DIR/modules/ssl.sh" ;;
        04|4)  bash "$PANEL_DIR/modules/antimulti.sh" ;;
        05|5)  bash "$PANEL_DIR/modules/torrentblock.sh" ;;
        06|6)  bash "$PANEL_DIR/modules/badvpn.sh" ;;
        07|7)  bash "$PANEL_DIR/modules/dropbear.sh" ;;
        08|8)  bash "$PANEL_DIR/modules/users.sh" ;;
        09|9)  bash "$PANEL_DIR/modules/ports.sh" ;;
        10)    bash "$PANEL_DIR/modules/net_tune.sh" ;;
        11)    bash "$PANEL_DIR/modules/watchdog.sh" ;;
        12)    bash "$PANEL_DIR/modules/services.sh" ;;
        13)    bash "$PANEL_DIR/modules/diagnose.sh" ;;
        14)    printf '\n  BBR: %b\n  Algoritmos cargados: %s\n  Kernel: %s\n' "$bbr_state" "${available:-desconocidos}" "$(uname -r)"; pause_enter ;;
        15)    bash "$PANEL_DIR/modules/net_tune.sh" --revert; pause_enter ;;
        16)    bash "$PANEL_DIR/modules/uninstall.sh" ;;
        17)    bash "$PANEL_DIR/modules/installdist.sh" ;;
        18)    bash "$PANEL_DIR/modules/gaming.sh"; pause_enter ;;
        19)
            msg_header "KRAKER MASTER / BLOOD GAMING"
            if [[ -x "$PANEL_DIR/kraker-blood" ]]; then
                "$PANEL_DIR/kraker-blood" status || warn "No se pudo consultar la red."
                printf '\n'
                "$PANEL_DIR/kraker-blood" probe || warn "Hay fallos en el diagnóstico local."
                info "RTT local de BadVPN; no es ping al juego."
            else
                err "Blood no está instalado."
            fi
            pause_enter ;;
        00|0|volver|regresar) return 0 ;;
        q|Q|salir) exit 0 ;;
        *)     err "Opción inválida"; sleep 1 ;;
    esac
    return 0
}

while main_menu; do :; done
