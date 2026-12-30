#!/bin/bash
# ============================================================================
#  KRAKER v3.3 GAMING - DIAGNÓSTICO COMPLETO
#  Lee la REALIDAD (ss, systemctl, sysctl) en vez de lo que "dice el panel".
# ============================================================================

SOURCE_DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
[[ -f "$SOURCE_DIR/../lib/common.sh" ]] && source "$SOURCE_DIR/../lib/common.sh"

main() {
    check_root
    msg_header "DIAGNÓSTICO COMPLETO"

    echo -e "${CYAN}── SISTEMA ──${NC}"
    echo "  OS        : $(get_os)"
    echo "  Kernel    : $(uname -r)"
    echo "  Virtual   : $(systemd-detect-virt 2>/dev/null || echo desconocido)"
    echo "  IP local: $(get_ip)"
    echo "  Uptime    : $(uptime -p 2>/dev/null || uptime)"

    echo -e "\n${CYAN}── PUERTOS (real, con ss) ──${NC}"
    local p
    for p in 22 22022 80 143 442 443 7100 7200 7300; do
        if port_tcp "$p"; then
            printf "  ${GREEN}✔${NC} TCP %-5s %s\n" "$p" "$(port_owner "$p")"
        else
            printf "  ${RED}✘${NC} TCP %-5s cerrado\n" "$p"
        fi
    done

    echo -e "\n${CYAN}── SERVICIOS ──${NC}"
    local u
    for u in dropbear kraker-ssl kraker-gateway kraker-udp fail2ban; do
        systemctl cat "$u" >/dev/null 2>&1 || { printf "  ${GRAY}-${NC} %-18s no instalado\n" "$u"; continue; }
        local st; st=$(systemctl is-active "$u" 2>/dev/null)
        if [[ "$st" == "active" ]]; then
            printf "  ${GREEN}✔${NC} %-18s %s\n" "$u" "$st"
        else
            printf "  ${RED}✘${NC} %-18s %s\n" "$u" "$st"
        fi
    done

    echo -e "\n${CYAN}── RED / BBR ──${NC}"
    echo "  Congestión: $(sysctl -n net.ipv4.tcp_congestion_control 2>/dev/null)"
    echo "  qdisc     : $(sysctl -n net.core.default_qdisc 2>/dev/null)"
    echo "  BBR disp. : $(sysctl -n net.ipv4.tcp_available_congestion_control 2>/dev/null)"

    echo -e "\n${CYAN}── FIREWALL ──${NC}"
    if command -v ufw >/dev/null 2>&1; then
        ufw status 2>/dev/null | head -3 | sed 's/^/  /'
    fi
    if command -v netfilter-persistent >/dev/null 2>&1; then
        echo "  netfilter-persistent instalado (verifica estado y reglas manualmente)"
    else
        echo "  Persistencia: (fallback kraker-firewall-restore)"
        systemctl is-enabled kraker-firewall-restore >/dev/null 2>&1 && echo "    kraker-firewall-restore ✔" || echo "    sin persistencia detectada"
    fi

    echo -e "\n${CYAN}── WATCHDOG / TIMERS ──${NC}"
    systemctl list-timers 'kraker-*' --no-pager 2>/dev/null | head -6 | sed 's/^/  /'

    echo -e "\n${CYAN}── USUARIOS ──${NC}"
    if [[ -s "$KRAKER_USER_DB" ]]; then
        awk -F'|' 'NF>=4{printf "  %-16s exp:%s ips:%s\n",$1,$3,$4}' "$KRAKER_USER_DB"
    else
        echo "  (sin usuarios)"
    fi

    echo -e "\n${CYAN}── CRONTAB (debe estar limpio de kraker) ──${NC}"
    crontab -l 2>/dev/null | grep -i kraker | sed 's/^/  /' || true
    info "No se modifica el cron automáticamente."

    echo -e "\n${BARRA}"
    echo "  Revisa cada servicio antes de modificar firewall o activar watchdog."
    pause_enter
}

main "$@"
exit 0
