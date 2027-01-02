#!/usr/bin/env bash
# KRAKER MASTER GAMING PRO — dashboard enmarcado. Conserva módulos v3.3.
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
# Interfaz enmarcada; no usa fuentes externas, emoji ni animaciones.
# Los colores son ANSI estándar y los bordes se ajustan al ancho real.
screen_width() {
    local w
    w=$(tput cols 2>/dev/null) || w=${COLUMNS:-80}
    [[ $w =~ ^[1-9][0-9]{0,3}$ ]] || w=80
    printf '%s' "$w"
}
fit() {
    local value=$1 cols=$2
    if (( ${#value} > cols )); then
        value=${value:0:cols-1}~
    fi
    printf '%s%*s' "$value" "$((cols-${#value}))" ''
}
center() {
    local value=$1 cols=$2 left
    if (( ${#value} > cols )); then fit "$value" "$cols"; return; fi
    left=$(((cols-${#value})/2))
    printf '%*s%s%*s' "$left" '' "$value" "$((cols-left-${#value}))" ''
}
rule() {
    local left=$1 fill=$2 right=$3 color=${4:-$CYAN}
    local inner
    printf -v inner '%*s' "$((panel_w-2))" ''
    inner=${inner// /$fill}
    printf '%b%s%s%s%b\n' "$color" "$left" "$inner" "$right" "$NC"
}
box_start() { rule '╔' '═' '╗' "${1:-$CYAN}"; }
box_end() { rule '╚' '═' '╝' "${1:-$CYAN}"; }
box_row() {
    local message=$1 color=${2:-$WHITE} frame=${3:-$CYAN}
    printf '%b║%b %b%s%b %b║%b\n' "$frame" "$NC" "$color" "$(fit "$message" "$((panel_w-4))")" "$NC" "$frame" "$NC"
}
box_center() {
    local message=$1 color=${2:-$WHITE}
    printf '%b║%b %b%s%b %b║%b\n' "$CYAN" "$NC" "$color" "$(center "$message" "$((panel_w-4))")" "$NC" "$CYAN" "$NC"
}
tile_pair() {
    local a=$1 b=$2 a_color=${3:-$WHITE} b_color=${4:-$WHITE}
    local left right
    left=$(((panel_w-7)/2)); right=$((panel_w-7-left))
    if (( panel_w < 60 )); then
        box_row "$a" "$a_color"
        box_row "$b" "$b_color"
        return
    fi
    printf '%b║%b %b%s%b %b│%b %b%s%b %b║%b\n' "$CYAN" "$NC" "$a_color" "$(fit "$a" "$left")" "$NC" "$GRAY" "$NC" "$b_color" "$(fit "$b" "$right")" "$NC" "$CYAN" "$NC"
}
section_start() {
    local label=$1 color=$2
    box_start "$color"
    box_row "$label" "$color" "$color"
    rule '╟' '─' '╢' "$color"
}
option_row() {
    local number=$1 label=$2 frame=${3:-$CYAN} note=${4:-}
    local cols=$((panel_w-4)) prefix="[$number]  " text
    text="$prefix$label"
    if (( panel_w >= 72 )) && [[ -n $note ]] && (( ${#text}+${#note}+3 <= cols )); then
        printf -v text '%s%*s%s' "$text" "$((cols-${#text}-${#note}))" '' "$note"
    fi
    box_row "$text" "$WHITE" "$frame"
}
item() {
    # Los submenús comparten el mismo marco que las secciones principales.
    option_row "$1" "$2" "$CYAN"
}
header() {
    clear
    box_start
    if (( panel_w >= 60 )); then
        box_center "$(fit '██╲ ██    K R A K E R   M A S T E R' 40)" "$CYAN"
        box_center "$(fit '████      G A M I N G   P R O' 40)" "$MAGENTA"
        box_center "$(fit '██╱ ██    SERVER CONTROL' 40)" "$CYAN"
    else
        box_center 'KRAKER MASTER' "$CYAN"
        box_center 'GAMING PRO' "$MAGENTA"
    fi
    rule '╟' '─' '╢'
    box_center "$1" "$WHITE"
    box_end
}
service_state() {
    if ! command -v systemctl >/dev/null 2>&1; then printf 'NO DISPONIBLE'; return; fi
    local state
    state=$(systemctl is-active "$1" 2>/dev/null) || :
    case $state in
        active) printf 'ACTIVO' ;;
        failed) printf 'FALLO' ;;
        inactive|deactivating) printf 'NO ACTIVO' ;;
        activating|reloading) printf 'EN TRANSICION' ;;
        unknown) printf 'NO INSTALADO' ;;
        *) printf 'NO VERIFICADO' ;;
    esac
}
unit_state() { service_state "$1"; }
state_color() {
    case $1 in ACTIVO|DISPONIBLE) printf '%s' "$GREEN";; FALLO) printf '%s' "$RED";; *) printf '%s' "$YELLOW";; esac
}
status_row() {
    local label=$1 state=$2 color
    color=$(state_color "$state")
    if (( panel_w >= 60 )); then
        tile_pair "$label" "$state" "$WHITE" "$color"
    else
        box_row "$label: $state" "$color"
    fi
}
ram_bar() {
    local pct=$1 n i bar=''
    [[ $pct =~ ^[0-9]+$ ]] && (( pct <= 100 )) || { printf '----------'; return; }
    n=$((pct/10))
    for ((i=0;i<10;i++)); do
        if ((i<n)); then bar+="■"; else bar+="·"; fi
    done
    printf '%s' "$bar"
}
users_count() {
    if [[ -r ${KRAKER_USER_DB:-/etc/kraker/users.db} ]]; then
        awk -F'|' 'NF>=4 && $1!="" && !seen[$1]++ { n++ } END { print n+0 }' "${KRAKER_USER_DB:-/etc/kraker/users.db}"
    else
        printf '%s' 'NO DISPONIBLE'
    fi
}
last_probe_file() { printf '%s/blood-last-probe.tsv' "${KRAKER_STATE_DIR:-/etc/kraker}"; }
save_probe() {
    local output=$1 result stamp dest tmp
    # Tres puertos distintos y cinco intentos por puerto. Promedio ponderado
    # a partir de los RTT medios publicados por el binario, en microsegundos.
    result=$(printf '%s\n' "$output" | awk -F'|' '
      $1 ~ /^TCP (7100|7200|7300): OK [0-5]\/5[[:space:]]*$/ {
        split($1,a," "); port=a[2]; split(a[4],n,"/");
        if (seen[port]++) { bad=1; next }
        split($3,b,"="); split(b[2],m,"/");
        if (m[2] !~ /^[0-9]+$/ || m[2]>6000000) { bad=1; next }
        sum+=n[1]*m[2]; received+=n[1]; ports++
      }
      END {if (ports==3 && !bad) printf "%d\t%d",received,received?int(sum/received+0.5):0; else exit 1}
    ') || return 1
    dest=$(last_probe_file)
    [[ -d ${dest%/*} && ! -L ${dest%/*} && ! -L $dest ]] || return 1
    stamp=$(date +%s) || return 1
    tmp=$(mktemp "${dest%/*}/.blood-last.XXXXXXXX") || return 1
    if ! (umask 077; printf '%s\t%s\n' "$stamp" "$result" > "$tmp") || ! mv -T -- "$tmp" "$dest"; then
        rm -f -- "$tmp"
        return 1
    fi
}
last_probe() {
    local dest stamp received mean
    dest=$(last_probe_file)
    probe_line='SIN PRUEBA'; probe_detail='Menú 14 > opción 02'
    [[ -f $dest && ! -L $dest ]] || return 0
    IFS=$'\t' read -r stamp received mean < "$dest" || return 0
    [[ $stamp =~ ^[0-9]{1,12}$ && $received =~ ^([0-9]|1[0-5])$ && $mean =~ ^[0-9]{1,7}$ ]] || return 0
    (( 10#$mean <= 6000000 )) || return 0
    if (( received == 0 )); then
        probe_line='SIN RESPUESTA'
    else
        probe_line=$(awk -v u="$mean" 'BEGIN{printf "%.3f ms",u/1000}')
    fi
    probe_detail="$received/15 · $(date -d "@$stamp" '+%d/%m %H:%M' 2>/dev/null || printf 'fecha desconocida')"
}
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
    local rc=0 output
    if [[ ! -x "$PANEL_DIR/kraker-blood" ]]; then
        err "Blood no está instalado. Compila y ejecuta install-dashboard.sh."
    elif [[ ${1:-} == probe ]]; then
        printf '  Ejecutando 15 rondas locales de BadVPN...\n'
        output=$("$PANEL_DIR/kraker-blood" "$@") || rc=$?
        printf '%s\n' "$output"
        if (( rc == 0 || rc == 1 )); then
            save_probe "$output" || warn "No se pudo registrar esta prueba."
        fi
        (( rc == 0 )) || warn "Diagnóstico con fallos (código $rc)."
    else
        "$PANEL_DIR/kraker-blood" "$@" || rc=$?
        (( rc == 0 )) || warn "Diagnóstico con fallos (código $rc)."
    fi
    pause_enter
}
back() { rule '╟' '─' '╢'; item 00 'Volver al menú principal'; box_end; }
read_sub() { printf '\n  Elige una opción: '; read -r choice; }

ssl_menu() {
    local choice
    while true; do
        header 'Conexiones / SSL y WebSocket'
        printf '  Gateway: %s  |  Stunnel: %s\n' "$(unit_state kraker-gateway)" "$(unit_state kraker-ssl)"
        section_start 'ACCIONES TLS' "$CYAN"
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
        section_start 'ACCIONES BADVPN' "$CYAN"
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
        section_start 'DIAGNOSTICO NATIVO' "$CYAN"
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
        section_start 'ACCIONES WATCHDOG' "$CYAN"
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
    local width panel_w ip os cc qdisc ram_total ram_used ram_pct load blood
    local probe_line probe_detail bbr vpn ssh tls watchdog fail2ban users rc
    width=$(screen_width)
    panel_w=$((width-1))
    (( panel_w <= 76 )) || panel_w=76
    (( panel_w >= 24 )) || panel_w=24
    ip=$(get_ip); os=$(get_os)
    cc=$(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null) || cc='desconocido'
    qdisc=$(sysctl -n net.core.default_qdisc 2>/dev/null) || qdisc='desconocido'
    load=$(awk '{print $1}' /proc/loadavg 2>/dev/null) || load='?'
    read -r ram_total ram_used < <(free -m | awk '/Mem:/{print $2, $3}')
    ram_pct='?'
    if [[ $ram_total =~ ^[0-9]+$ && $ram_used =~ ^[0-9]+$ ]] && (( ram_total > 0 )); then
        ram_pct=$((ram_used*100/ram_total))
    fi
    blood='NO INSTALADO'; [[ ! -x "$PANEL_DIR/kraker-blood" ]] || blood='DISPONIBLE'
    bbr='NO ACTIVO'; [[ $cc != bbr ]] || bbr='ACTIVO'
    [[ $cc != desconocido ]] || bbr='NO VERIFICADO'
    vpn=$(service_state kraker-udp)
    ssh=$(service_state dropbear)
    tls=$(service_state kraker-gateway)
    if [[ $tls != ACTIVO ]]; then
        local stunnel
        stunnel=$(service_state kraker-ssl)
        [[ $stunnel != ACTIVO ]] || tls=ACTIVO
    fi
    watchdog=$(service_state kraker-watchdog.timer)
    fail2ban=$(service_state fail2ban)
    users=$(users_count)
    last_probe
    header 'CENTRO DE ADMINISTRACION · v3.3'
    box_start
    box_row "$os"
    box_row "IP: $ip"
    if (( panel_w >= 60 )); then
        tile_pair "TCP: $cc" "Cola: $qdisc" "$CYAN" "$CYAN"
    else
        box_row "TCP: $cc / $qdisc" "$CYAN"
    fi
    rule '╟' '─' '╢'
    if (( panel_w >= 60 )); then
        tile_pair 'RAM UTILIZADA' 'CARGA 1 MIN' "$CYAN" "$CYAN"
        tile_pair "${ram_pct}%  [$(ram_bar "$ram_pct")]" "$load" "$GREEN" "$WHITE"
        rule '╟' '─' '╢'
        tile_pair 'RTT LOCAL BADVPN' 'USUARIOS REGISTRADOS' "$CYAN" "$CYAN"
        tile_pair "$probe_line" "$users" "$GREEN" "$WHITE"
        tile_pair "$probe_detail" 'Registros del panel' "$GRAY" "$GRAY"
    else
        box_row "RAM: ${ram_pct}%  [$(ram_bar "$ram_pct")]" "$GREEN"
        box_row "Carga 1 min: $load"
        box_row "RTT local: $probe_line" "$GREEN"
        box_row "$probe_detail" "$GRAY"
        box_row "Usuarios registrados: $users"
    fi
    box_end
    section_start 'ESTADO DE SERVICIOS' "$CYAN"
    status_row 'BBR' "$bbr"
    status_row 'BADVPN UDP' "$vpn"
    status_row 'BLOOD NATIVO' "$blood"
    status_row 'DROPBEAR SSH' "$ssh"
    status_row 'SSL / WEBSOCKET' "$tls"
    status_row 'WATCHDOG' "$watchdog"
    status_row 'FAIL2BAN' "$fail2ban"
    box_end
    section_start 'GESTION DE CONEXIONES' "$CYAN"
    option_row 01 'Instalación automática' "$CYAN"
    option_row 02 'SSL / WebSocket' "$CYAN" 'TCP 443'
    option_row 03 'BadVPN UDP Gaming' "$CYAN" '7100 / 7200 / 7300'
    option_row 04 'Dropbear SSH' "$CYAN" '80 / 143 / 442'
    option_row 05 'Puertos y firewall' "$CYAN"
    option_row 06 'Administrador de servicios' "$CYAN"
    box_end "$CYAN"
    section_start 'USUARIOS Y PROTECCION' "$MAGENTA"
    option_row 07 'Administrador de usuarios' "$MAGENTA"
    option_row 08 'Protección Fail2Ban' "$MAGENTA"
    option_row 09 'Diagnóstico multisesión TTY' "$MAGENTA"
    option_row 10 'Diagnóstico P2P' "$MAGENTA"
    box_end "$MAGENTA"
    section_start 'GAMING PERFORMANCE' "$GREEN"
    option_row 11 'Configurar TCP BBR' "$GREEN"
    option_row 12 'Consultar estado BBR' "$GREEN"
    option_row 13 'Diagnóstico Gaming' "$GREEN"
    option_row 14 'Diagnóstico Blood nativo' "$GREEN"
    box_end "$GREEN"
    section_start 'MANTENIMIENTO' "$YELLOW"
    option_row 15 'Watchdog automático' "$YELLOW"
    option_row 16 'Diagnóstico completo' "$YELLOW"
    option_row 17 'Restaurar ajustes de red' "$YELLOW"
    option_row 18 'Preparar instalador' "$YELLOW"
    box_row '[19]  Desinstalar panel' "$RED" "$YELLOW"
    box_end "$YELLOW"
    box_start "$GRAY"
    if (( panel_w >= 60 )); then
        box_row '[00] Actualizar pantalla                 [Q] Salir' "$WHITE" "$GRAY"
    else
        box_row '[00] Actualizar pantalla' "$WHITE" "$GRAY"
        box_row '[Q] Salir' "$WHITE" "$GRAY"
    fi
    box_end "$GRAY"
    local opt
    printf '\n  %broot@kraker%b ~# Selecciona una opción: ' "$GREEN" "$NC"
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
