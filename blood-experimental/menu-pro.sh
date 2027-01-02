#!/usr/bin/env bash
# KRAKER MASTER v3.3 GAMING PRO — interfaz. Conserva módulos v3.3.
PANEL_DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
source "$PANEL_DIR/lib/common.sh"
check_root

# Compatibilidad con los comandos anteriores y las tareas de sistema.
case "${1:-}" in
    bbr) shift; exec bash "$PANEL_DIR/modules/net_tune.sh" "$@" ;;
    badvpn) shift; exec bash "$PANEL_DIR/modules/badvpn.sh" "$@" ;;
    dropbear) shift; exec bash "$PANEL_DIR/modules/dropbear.sh" "$@" ;;
    puertos|ports) shift; exec bash "$PANEL_DIR/modules/ports.sh" "$@" ;;
    ssl) shift; exec bash "$PANEL_DIR/modules/ssl.sh" "$@" ;;
    usuarios) shift; exec bash "$PANEL_DIR/modules/users.sh" "$@" ;;
    watchdog) shift; exec bash "$PANEL_DIR/modules/watchdog.sh" "$@" ;;
    servidor-instalacion|dist) shift; exec bash "$PANEL_DIR/modules/installdist.sh" "$@" ;;
    gaming) shift; exec bash "$PANEL_DIR/modules/gaming.sh" "$@" ;;
    --clean-users) exec bash "$PANEL_DIR/modules/users.sh" --clean ;;
    blood)
        shift
        [[ -x "$PANEL_DIR/kraker-blood" ]] || { err "Blood no está instalado."; exit 1; }
        (( $# )) || set -- status
        exec "$PANEL_DIR/kraker-blood" "$@" ;;
    '') ;;
    *) err "Comando desconocido: $1"; exit 2 ;;
esac

ensure_dirs
# Las etiquetas son cortas para no romperse en aplicaciones SSH móviles.
section() { printf '\n  %b%s%b\n' "$CYAN" "$1" "$NC"; }
item() { printf '  %b[%s]%b %s\n' "$YELLOW" "$1" "$NC" "$2"; }
pair() {
    if (( width >= 72 )); then
        printf '  %b[%s]%b %-27s %b[%s]%b %s\n' "$YELLOW" "$1" "$NC" "$2" "$YELLOW" "$3" "$NC" "$4"
    else
        item "$1" "$2"
        item "$3" "$4"
    fi
}
line() {
    if (( width >= 72 )); then
        printf '%b%s%b\n' "$GRAY" '────────────────────────────────────────────────────────────────────' "$NC"
    else
        printf '%b%s%b\n' "$GRAY" '──────────────────────────────────' "$NC"
    fi
}
screen_width() {
    local w
    w=$(tput cols 2>/dev/null) || w=${COLUMNS:-80}
    [[ $w =~ ^[1-9][0-9]{0,3}$ ]] || w=80
    printf '%s' "$w"
}
header() {
    clear
    line
    printf '  %bKRAKER MASTER%b  /  %bGAMING PRO%b\n' "$CYAN" "$NC" "$GREEN" "$NC"
    printf '  %s\n' "$1"
    line
}
unit_state() { systemctl is-active --quiet "$1" 2>/dev/null && printf 'activo' || printf 'no activo'; }
confirm() {
    local ans
    printf '\n  %b%s%b\n' "$YELLOW" "$1" "$NC"
    read -r -p '  ¿Continuar? [s/N]: ' ans || return 1
    [[ ${ans,,} == s || ${ans,,} == si || ${ans,,} == sí ]]
}
run_module() {
    local module=$1 rc=0
    shift
    bash "$PANEL_DIR/modules/$module.sh" "$@" || rc=$?
    (( rc == 0 )) || warn "La operación terminó con código $rc. Revisa el mensaje anterior."
    pause_enter
}
run_native() {
    local rc=0
    if [[ ! -x "$PANEL_DIR/kraker-blood" ]]; then
        err "Blood no está instalado. Compila y ejecuta install-pro.sh desde el repositorio."
    else
        "$PANEL_DIR/kraker-blood" "$@" || rc=$?
        (( rc == 0 )) || warn "Diagnóstico con fallos (código $rc)."
    fi
    pause_enter
}
back() { item 00 'Volver al menú principal'; }
read_sub() { printf '\n  Elige una opción: '; read -r choice; }

ssl_menu() {
    local choice
    while true; do
        header 'Conexiones / SSL y WebSocket'
        printf '  Gateway: %s  |  Stunnel: %s\n' "$(unit_state kraker-gateway)" "$(unit_state kraker-ssl)"
        item 01 'Consultar estado TLS'
        item 02 'Configurar TLS / WebSocket'
        item 03 'Configurar Stunnel TLS'
        item 04 'Detener TLS propio'
        back
        read_sub || return 0
        case $choice in
            01|1) systemctl status kraker-gateway kraker-ssl --no-pager || :; pause_enter ;;
            02|2) if confirm 'La reconfiguración TLS puede desconectar jugadores.'; then run_module ssl --auto-python --reconfigure; fi ;;
            03|3) if confirm 'Cambiar a Stunnel puede desconectar jugadores.'; then run_module ssl --auto-stunnel --reconfigure; fi ;;
            04|4) if confirm 'Detener TLS desconectará clientes TLS. OpenSSH no se modifica.'; then
                # Se delega en la opción original 3 del módulo v3.3.
                printf '3\n' | bash "$PANEL_DIR/modules/ssl.sh" || warn 'Revisa el estado de TLS.'
                pause_enter
            fi ;;
            0|00|q|Q) return 0 ;;
            *) err 'Opción inválida.'; pause_enter ;;
        esac
    done
}
udp_menu() {
    local choice
    while true; do
        header 'Conexiones / BadVPN UDP'
        printf '  Servicio: %s\n  Puertos locales: 7100 / 7200 / 7300\n' "$(unit_state kraker-udp)"
        item 01 'Verificar BadVPN'
        item 02 'Instalar si falta / comprobar'
        item 03 'Diagnóstico nativo Blood'
        item 04 'Diagnóstico Python (alternativo)'
        item 05 'Reconfigurar BadVPN'
        back
        read_sub || return 0
        case $choice in
            01|1) run_module badvpn --check ;;
            02|2) if confirm 'Instala BadVPN si falta; conserva el servicio activo.'; then run_module badvpn --yes; fi ;;
            03|3) run_native probe ;;
            04|4) run_module badvpn --benchmark ;;
            05|5) if confirm 'Reconfigurar BadVPN cortará los túneles UDP existentes.'; then
                # El módulo original hace su propia pausa.
                bash "$PANEL_DIR/modules/badvpn.sh" --reconfigure || { warn 'Revisa el error anterior.'; pause_enter; }
            fi ;;
            0|00|q|Q) return 0 ;;
            *) err 'Opción inválida.'; pause_enter ;;
        esac
    done
}
blood_menu() {
    local choice
    while true; do
        header 'Rendimiento / Blood nativo'
        [[ -x "$PANEL_DIR/kraker-blood" ]] && printf '  Ejecutable disponible.\n' || printf '  Ejecutable no instalado.\n'
        printf '  El diagnóstico local no mide el ping al juego.\n'
        item 01 'Consultar BBR y qdisc'
        item 02 'Prueba BadVPN (15 rondas)'
        item 03 'Demostración de métricas'
        back
        read_sub || return 0
        case $choice in
            01|1) run_native status ;;
            02|2) run_native probe ;;
            03|3) run_native stats 3 100 200 300 ;;
            0|00|q|Q) return 0 ;;
            *) err 'Opción inválida.'; pause_enter ;;
        esac
    done
}
watchdog_menu() {
    local choice
    while true; do
        header 'Mantenimiento / Watchdog'
        printf '  Timer: %s\n' "$(unit_state kraker-watchdog.timer)"
        item 01 'Consultar estado y eventos'
        item 02 'Instalar / activar supervisor'
        item 03 'Retirar supervisor'
        back
        read_sub || return 0
        case $choice in
            01|1) run_module watchdog --status ;;
            02|2) if confirm 'Activar recuperación automática de servicios.'; then run_module watchdog --install; fi ;;
            03|3) if confirm 'Desactivar la recuperación automática.'; then run_module watchdog --remove; fi ;;
            0|00|q|Q) return 0 ;;
            *) err 'Opción inválida.'; pause_enter ;;
        esac
    done
}
main_menu() {
    local width ip os cc qdisc ram_total ram_used ram_pct load blood
    width=$(screen_width)
    ip=$(get_ip); os=$(get_os)
    cc=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null) || cc='desconocido'
    qdisc=$(sysctl -n net.core.default_qdisc 2>/dev/null) || qdisc='desconocido'
    load=$(awk '{print $1}' /proc/loadavg 2>/dev/null) || load='?'
    read -r ram_total ram_used < <(free -m | awk '/Mem:/{print $2, $3}')
    ram_pct='?'
    if [[ $ram_total =~ ^[0-9]+$ && $ram_used =~ ^[0-9]+$ ]] && (( ram_total > 0 )); then
        ram_pct=$((ram_used*100/ram_total))
    fi
    blood='no instalado'; [[ ! -x "$PANEL_DIR/kraker-blood" ]] || blood='disponible'
    header 'Centro de administración · v3.3'
    printf '  %s\n  IP local: %s\n' "$os" "$ip"
    printf '  Carga 1 min: %s  |  RAM: %s%%\n' "$load" "$ram_pct"
    printf '  TCP: %s  |  Qdisc: %s\n' "$cc" "$qdisc"
    printf '  BadVPN: %s  |  Blood: %s\n' "$(unit_state kraker-udp)" "$blood"
    section 'CONEXIONES'
    pair 01 'Instalación rápida' 02 'SSL / WebSocket'
    pair 03 'BadVPN / UDP' 04 'Dropbear SSH'
    pair 05 'Puertos y firewall' 06 'Gestor de servicios'
    section 'USUARIOS Y SEGURIDAD'
    pair 07 'Administrar usuarios' 08 'Configurar Fail2Ban'
    pair 09 'Diagnóstico de TTY' 10 'Diagnóstico P2P'
    section 'RENDIMIENTO GAMING'
    pair 11 'Configurar BBR' 12 'Estado de BBR'
    pair 13 'Diagnóstico Gaming' 14 'Diagnóstico Blood'
    section 'MANTENIMIENTO'
    pair 15 'Watchdog' 16 'Diagnóstico completo'
    pair 17 'Revertir ajuste de red' 18 'Preparar paquete'
    printf '  %b[19] Desinstalar panel%b\n' "$RED" "$NC"
    line
    if (( width >= 72 )); then
        printf '  %b[00]%b Actualizar pantalla    %b[Q]%b Salir\n' "$YELLOW" "$NC" "$YELLOW" "$NC"
    else
        item 00 'Actualizar pantalla'
        item Q 'Salir'
    fi
    local opt
    printf '\n  Elige una opción: '
    read -r opt || return 1
    case $opt in
        01|1) run_module quickstart ;;
        02|2) ssl_menu ;;
        03|3) udp_menu ;;
        04|4) if confirm 'Configurar Dropbear puede reiniciar sus conexiones.'; then run_module dropbear --yes; fi ;;
        05|5) run_module ports ;;
        06|6) bash "$PANEL_DIR/modules/services.sh" ;;
        07|7) bash "$PANEL_DIR/modules/users.sh" ;;
        08|8) if confirm 'Configurar Fail2Ban puede cambiar sus reglas activas.'; then run_module security; fi ;;
        09|9) run_module antimulti ;;
        10) run_module torrentblock ;;
        11) if confirm 'Aplicar BBR cambia el control de congestión TCP.'; then run_module net_tune; fi ;;
        12) run_module net_tune --status ;;
        13) run_module gaming ;;
        14) blood_menu ;;
        15) watchdog_menu ;;
        16) bash "$PANEL_DIR/modules/diagnose.sh" ;;
        17) if confirm 'Restaurar el ajuste de red registrado.'; then run_module net_tune --revert; fi ;;
        18) run_module installdist ;;
        19) bash "$PANEL_DIR/modules/uninstall.sh"; [[ -f "$PANEL_DIR/menu.sh" ]] || return 1; pause_enter ;;
        00|0) ;;
        q|Q|salir) return 1 ;;
        *) err 'Opción inválida. Elige 01–19, 00 o Q.'; pause_enter ;;
    esac
    return 0
}
while main_menu; do :; done
