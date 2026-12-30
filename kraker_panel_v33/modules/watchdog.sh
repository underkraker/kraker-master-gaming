#!/bin/bash
# ============================================================================
#  KRAKER v3.3 GAMING - WATCHDOG (supervisor único)   (reescrito)
#  ---------------------------------------------------------------------------
#  BUGS QUE CORRIGE DEL ORIGINAL:
#
#  1) El watchdog se ejecutaba por CRON cada minuto y, cuando "detectaba caído",
#     lanzaba una SEGUNDA instancia en `screen`. Resultado: dos badvpn peleando
#     por el mismo puerto, y el puerto "se cerraba" intermitentemente.
#     AHORA hay UN solo supervisor: systemd (Restart=always). El watchdog solo
#     hace `systemctl restart` si la comprobación de PUERTO falla, nunca lanza
#     procesos sueltos.
#
#  2) Comprobaba el servicio con `pgrep -x` (frágil: el nombre del proceso no
#     siempre coincide). AHORA comprueba el PUERTO real con ss. Si el puerto
#     escucha, el servicio está bien aunque el nombre cambie.
#
#  3) Se ejecutaba por cron, compitiendo con los otros scripts. AHORA es un
#     systemd timer (más limpio, con logs en journal y sin duplicados).
#
#  Uso:  kraker watchdog            -> instalar/activar
#        kraker watchdog --run      -> una pasada (lo llama el timer)
#        kraker watchdog --remove   -> quitar
# ============================================================================

SOURCE_DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
[[ -f "$SOURCE_DIR/../lib/common.sh" ]] && source "$SOURCE_DIR/../lib/common.sh"

LOG="$KRAKER_LOG_DIR/watchdog.log"

# Servicios a vigilar, AGRUPADOS por unidad.
# Formato: "unidad|puertos|proto"
#   - La unidad se considera sana si está activa y posee todos los puertos esperados.
#   - Se reinicia como MÁXIMO UNA VEZ por unidad en cada pasada.
SERVICES=(
    "dropbear|80 143 442|tcp"  # el 22 es de sshd, no de dropbear
    "kraker-ssl|443|tcp"
    "kraker-gateway|443|tcp"
    "kraker-udp|7100 7200 7300|tcp"
)

STATE="$KRAKER_STATE_DIR/watchdog.state"
COOLDOWN=300        # segundos mínimos entre reinicios de la MISMA unidad
MAX_FAILS=3         # tras N intentos fallidos seguidos, deja de insistir

# --- estado persistente por unidad: "<ts_ultimo_reinicio> <fallos>" ---
state_get() {
    local unit=$1
    [[ -f "$STATE" ]] || { echo "0 0"; return; }
    local line
    line=$(grep "^${unit} " "$STATE" 2>/dev/null | tail -1)
    [[ -z "$line" ]] && { echo "0 0"; return; }
    echo "${line#* }"
}
state_set() {
    local unit=$1 ts=$2 fails=$3
    mkdir -p "$KRAKER_STATE_DIR"
    touch "$STATE"
    grep -v "^${unit} " "$STATE" > "${STATE}.tmp" 2>/dev/null || true
    echo "$unit $ts $fails" >> "${STATE}.tmp"
    mv "${STATE}.tmp" "$STATE"
}

any_port_up() {
    local ports=$1 proto=$2 unit=$3 p
    for p in $ports; do
        case "$proto" in
            tcp) unit_port "$unit" "$p" || return 1 ;;
            udp) return 1 ;;
        esac
    done
    return 0
}

check_unit() {
    local unit=$1 ports=$2 proto=$3
    # Solo si la unidad existe y está habilitada
    systemctl cat "$unit" >/dev/null 2>&1 || return 0
    systemctl is-enabled --quiet "$unit" 2>/dev/null || return 0

    # kraker-ssl y kraker-gateway comparten el 443 y tienen Conflicts= mutuo.
    # Si los dos estuvieran habilitados, el watchdog los reiniciaría en
    # alternancia infinitamente. Solo se vigila el que esté activo.
    if [[ "$unit" == "kraker-gateway" ]] && systemctl is-active --quiet kraker-ssl 2>/dev/null; then
        return 0
    fi
    if [[ "$unit" == "kraker-ssl" ]] && systemctl is-active --quiet kraker-gateway 2>/dev/null; then
        return 0
    fi

    local active=0
    systemctl is-active --quiet "$unit" 2>/dev/null && active=1

    # Sana = activa y dueña de los puertos esperados; no reiniciar si está activa.
    if (( active == 1 )) && any_port_up "$ports" "$proto" "$unit"; then
        # recuperado: limpiar contador de fallos si lo había
        local ts fails
        read -r ts fails < <(state_get "$unit")
        [[ "${fails:-0}" != "0" ]] && state_set "$unit" "${ts:-0}" 0
        return 0
    fi

    if (( active )); then
        warn "$unit activo pero con puertos faltantes; revisión manual, sin reinicio."
        return 0
    fi
    # --- a partir de aquí está caído ---
    local last fails now
    read -r last fails < <(state_get "$unit")
    [[ "${last:-}" =~ ^[0-9]{1,12}$ ]] || last=0
    [[ "${fails:-}" =~ ^[0-9]{1,3}$ ]] || fails=0
    now=$(date +%s)

    # Límite de intentos: no entrar en bucle de reinicios eternos
    if (( fails >= MAX_FAILS )); then
        echo "[$(date '+%F %T')] $unit: $fails intentos fallidos. SE DEJA DE REINTENTAR (revisar a mano)." >>"$LOG"
        return 0
    fi
    # Cooldown: nunca reiniciar dos veces seguidas en menos de COOLDOWN segundos
    if (( now - last < COOLDOWN )); then
        echo "[$(date '+%F %T')] $unit caído, pero en cooldown ($((COOLDOWN - (now-last)))s). No se reinicia aún." >>"$LOG"
        return 0
    fi

    echo "[$(date '+%F %T')] CAÍDO: $unit (puertos $ports/$proto no escuchan). Reiniciando..." >>"$LOG"
    systemctl restart "$unit" >/dev/null 2>&1
    sleep 2

    if systemctl is-active --quiet "$unit" 2>/dev/null && any_port_up "$ports" "$proto" "$unit"; then
        echo "[$(date '+%F %T')] RESTAURADO: $unit" >>"$LOG"
        state_set "$unit" "$now" 0
    else
        local nf=$((fails+1))
        echo "[$(date '+%F %T')] FALLÓ reinicio de $unit (intento $nf/$MAX_FAILS)." >>"$LOG"
        state_set "$unit" "$now" "$nf"
    fi
}

run_once() {
    ensure_dirs
    exec 7>"$KRAKER_STATE_DIR/watchdog.lock"
    flock -n 7 || return 0
    local svc unit ports proto
    for svc in "${SERVICES[@]}"; do
        IFS='|' read -r unit ports proto <<<"$svc"
        check_unit "$unit" "$ports" "$proto"
    done
    return 0
}

install_timer() {
    msg_header "WATCHDOG · INSTALANDO TIMER SYSTEMD"

    cat > /etc/systemd/system/kraker-watchdog.service <<EOF
[Unit]
Description=KRAKER - Watchdog (verificación por puerto)
After=network.target

[Service]
Type=oneshot
ExecStart=/bin/bash $SOURCE_DIR/watchdog.sh --run
StandardOutput=journal
StandardError=journal
EOF

    cat > /etc/systemd/system/kraker-watchdog.timer <<'EOF'
[Unit]
Description=KRAKER - Revisión de servicios cada 60s

[Timer]
OnBootSec=60s
OnUnitActiveSec=60s
AccuracySec=5s
Persistent=true

[Install]
WantedBy=timers.target
EOF

    systemctl daemon-reload && systemctl enable --now kraker-watchdog.timer || return 1

    ok "Timer kraker-watchdog activo (cada 60s, solo reinicia si el PUERTO está caído)"
    info "No lanza procesos en screen: un solo supervisor (systemd Restart=always)."
    info "Log: $LOG"
    info "Estado: systemctl list-timers kraker-watchdog.timer"
}

remove_timer() {
    msg_header "WATCHDOG · QUITANDO"
    systemctl disable --now kraker-watchdog.timer || return 1
    rm -f /etc/systemd/system/kraker-watchdog.timer /etc/systemd/system/kraker-watchdog.service
    systemctl daemon-reload || return 1
    ok "Watchdog eliminado"
}

status() {
    msg_header "WATCHDOG · ESTADO"
    if systemctl is-active --quiet kraker-watchdog.timer 2>/dev/null; then
        ok "Timer activo"
        systemctl list-timers kraker-watchdog.timer --no-pager 2>/dev/null | sed 's/^/    /'
    else
        warn "Timer no activo (los servicios no se auto-recuperan)"
    fi
    echo
    info "Últimos eventos:"
    [[ -f "$LOG" ]] && tail -n 12 "$LOG" | sed 's/^/    /' || info "  (sin eventos)"
}

main() {
    check_root
    case "${1:-install}" in
        --run|run)      run_once; exit $? ;;
        --remove|remove) remove_timer; exit $? ;;
        --status|status) status; exit 0 ;;
    esac
    install_timer || return 1
    [[ ${1:-} != --install ]] || return 0
    echo; status
    pause_enter
}

main "$@"
exit $?
