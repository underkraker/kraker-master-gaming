#!/bin/bash
# shellcheck disable=SC2034,SC2120  # colores/helpers usados por los módulos que hacen source
# ============================================================================
#  KRAKER MASTER v3.3 GAMING - Librería común (CORREGIDO)
#  ---------------------------------------------------------------------------
#  Reemplaza a utils.sh del repo original.
#
#  CAMBIOS CLAVE:
#   * get_status() y port_alive() comprueban TCP **y** UDP sin falsos positivos.
#   * port_owner() dice QUIÉN ocupa un puerto antes de matarlo (nunca a ciegas).
#   * harden_service() / persistent_unit(): utilidades para dejar servicios que
#     sobreviven a reboots y no se "cierran solos".
#   * persist_ports(): guarda reglas de firewall para que los puertos NO se
#     vuelvan a cerrar tras reiniciar el VPS.
#   * Sin licencias, sin telemetría, sin llamadas a dominios de terceros.
# ============================================================================

# --- Colores ---
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
BLUE='\033[0;34m'; MAGENTA='\033[0;35m'; CYAN='\033[0;36m'
WHITE='\033[1;37m'; GRAY='\033[0;90m'; NC='\033[0m'

ON="${GREEN}●${NC}"; OFF="${RED}○${NC}"
BARRA="${GRAY}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
B_TOP="${GRAY}╔══════════════════════════════════════════════════════════════╗${NC}"
B_BOT="${GRAY}╚══════════════════════════════════════════════════════════════╝${NC}"

KRAKER_STATE_DIR="/etc/kraker"
KRAKER_USER_DB="/etc/kraker/users.db"
KRAKER_LOG_DIR="/var/log/kraker"

# clear() solo si hay terminal; si no (cron, pipe, log) no hace nada.
# Sin esto, "TERM environment variable not set" ensuciaba los logs.
clear() {
    [[ -t 1 && -n "${TERM:-}" ]] && command clear "$@" 2>/dev/null
    return 0
}

# ---------------------------------------------------------------------------
#  UI
# ---------------------------------------------------------------------------
msg_banner() {
    clear
    echo -e "        ${CYAN}🐲  K R A K E R   M A S T E R   ${GREEN}v3.3 GAMING${NC}"
    echo -e "${GRAY}──────────────────────────────────────────────────────────────${NC}"
    echo -e "              ${GRAY}[ CORREGIDO · SIN LICENCIAS ]${NC}"
}

msg_header() {
    clear
    echo -e "${B_TOP}"
    echo -e "  ${CYAN}▸ $1${NC}"
    echo -e "${B_BOT}"
}

ok()   { echo -e "  ${GREEN}✔${NC} $1"; }
err()  { echo -e "  ${RED}✘${NC} $1"; }
warn() { echo -e "  ${YELLOW}!${NC} $1"; }
info() { echo -e "  ${GRAY}·${NC} $1"; }
die()  { err "$1"; exit 1; }

pause_enter() { echo -e "\n${YELLOW}ENTER para continuar...${NC}"; read -r _; }

check_root() {
    [[ $EUID -ne 0 ]] && die "Este panel debe ejecutarse como ROOT (sudo su -)"
    return 0
}

# ---------------------------------------------------------------------------
#  Detección de puertos  (aquí estaba el bug de "DETENIDO" falso)
# ---------------------------------------------------------------------------
port_tcp() { [[ -n "$(ss -Htnl "sport = :$1" 2>/dev/null)" ]]; }
port_udp() { [[ -n "$(ss -Hunl "sport = :$1" 2>/dev/null)" ]]; }

# get_status <puerto> [tcp|udp|any]
get_status() {
    local p=$1 proto=${2:-any}
    case "$proto" in
        tcp) port_tcp "$p" && echo -e "$ON" || echo -e "$OFF" ;;
        udp) port_udp "$p" && echo -e "$ON" || echo -e "$OFF" ;;
        *)   { port_tcp "$p" || port_udp "$p"; } && echo -e "$ON" || echo -e "$OFF" ;;
    esac
}

# Quién escucha en un puerto (para no matar a ciegas)
port_owner() {
    local p=$1 who=""
    who=$(ss -Htnlp "sport = :$p" 2>/dev/null | sed -n 's/.*users:((\"\([^\"]*\)\".*/\1/p' | head -1)
    [[ -z "$who" ]] && who=$(ss -Hunlp "sport = :$p" 2>/dev/null | sed -n 's/.*users:((\"\([^\"]*\)\".*/\1/p' | head -1)
    echo "${who:-desconocido}"
}

list_listening() {
    echo -e "${CYAN}TCP:${NC} $(ss -Htln 2>/dev/null | awk '{print $4}' | grep -oE '[0-9]+$' | sort -n -u | tr '\n' ' ')"
    echo -e "${CYAN}UDP:${NC} $(ss -Huln 2>/dev/null | awk '{print $4}' | grep -oE '[0-9]+$' | sort -n -u | tr '\n' ' ')"
}

# ---------------------------------------------------------------------------
#  Dependencias
# ---------------------------------------------------------------------------
install_deps() {
    local need=() p
    for p in "$@"; do
        [[ $(dpkg-query -W -f='${Status}' "$p" 2>/dev/null) == "install ok installed" ]] || need+=("$p")
    done
    (( ${#need[@]} )) || return 0
    DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=300 -o Acquire::Retries=3 update || return 1
    DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=300 -o Acquire::Retries=3 install -y "${need[@]}"
}

persistent_unit() {
    local unit=$1
    systemctl daemon-reload && systemctl enable "$unit" && systemctl restart "$unit" || return 1
    sleep 1
    systemctl is-active --quiet "$unit" && systemctl is-enabled --quiet "$unit"
}

# UFW es el único gestor modificado; no se restaura un snapshot global de iptables.
persist_ports() {
    local proto=$1 p; shift
    [[ "$proto" == tcp || "$proto" == udp ]] || return 1
    command -v ufw >/dev/null || { err "UFW no instalado; configura tu firewall manualmente."; return 1; }
    for p in "$@"; do
        [[ "$p" =~ ^[0-9]{1,5}$ ]] && (( 10#$p >= 1 && 10#$p <= 65535 )) || return 1
        ufw allow "$p/$proto" || return 1
    done
    info "Reglas UFW guardadas; no se activa UFW automáticamente."
}

ssh_ports() {
    printf '%s\n' 22 22022
    if command -v sshd >/dev/null; then sshd -T 2>/dev/null | awk '$1=="port" {print $2}'; fi
    if [[ ${SSH_CONNECTION:-} =~ [[:space:]]([0-9]+)$ ]]; then printf '%s\n' "${BASH_REMATCH[1]}"; fi
}

unit_port() {
    local unit=$1 port=$2 pid
    pid=$(systemctl show -p MainPID --value "$unit" 2>/dev/null)
    [[ "$pid" =~ ^[1-9][0-9]*$ ]] || return 1
    ss -Hltnp "sport = :$port" 2>/dev/null | grep -F "pid=$pid," >/dev/null
}

# ---------------------------------------------------------------------------
#  Sistema
# ---------------------------------------------------------------------------
get_ip() {
    local ip
    ip=$(hostname -I 2>/dev/null | awk '{print $1}')
    [[ -z $ip ]] && ip=$(hostname -I 2>/dev/null | awk '{print $1}')
    echo "${ip:-desconocida}"
}

get_os() {
    . /etc/os-release 2>/dev/null && echo "${PRETTY_NAME:-Linux}" || echo "Linux"
}

get_active_users() {
    # Usuarios humanos reales con sesión (no daemons)
    who 2>/dev/null | awk '{print $1}' | sort -u | wc -l
}

ensure_dirs() {
    mkdir -p "$KRAKER_STATE_DIR" "$KRAKER_LOG_DIR" 2>/dev/null
    chmod 700 "$KRAKER_STATE_DIR" "$KRAKER_LOG_DIR" 2>/dev/null
    mkdir -p "$(dirname "$KRAKER_USER_DB")" 2>/dev/null
    [[ -f $KRAKER_USER_DB ]] || touch "$KRAKER_USER_DB" 2>/dev/null
    chmod 600 "$KRAKER_USER_DB" 2>/dev/null
}

# Verificación honesta: ¿el destino del túnel (SSH/Dropbear) está vivo?
detect_target_port() {
    local p
    for p in 80 143 442 22; do
        [[ "$(port_owner "$p")" =~ ^(dropbear|sshd)$ ]] && { echo "$p"; return 0; }
    done
    return 1
}
