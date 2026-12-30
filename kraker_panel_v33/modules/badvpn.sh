#!/bin/bash
# ============================================================================
#  KRAKER v3.3 GAMING - BADVPN / UDP GAMING (udpgw)   (reescrito)
#  ---------------------------------------------------------------------------
#  BUGS QUE CORRIGE DEL ORIGINAL:
#
#  1) Nice=-20 + CPUSchedulingPolicy=fifo/99 en el .service.
#     En VPS OpenVZ/LXC el kernel lo DENIEGA -> la unidad queda en "failed"
#     y los puertos 7100-7300 NUNCA abren. Ya se había parcheado, se mantiene
#     la corrección y se añade verificación real.
#
#  2) Se buscaba BadVPN por UDP. udpgw escucha por **TCP**. El panel mostraba
#     "DETENIDO" aunque estuviera corriendo. AHORA se monitorea TCP.
#
#  3) `StandardOutput=append:/var/log/kraker-udp.log` SIN rotación -> el log
#     crecía hasta llenar el disco (y con él caía el VPS). AHORA va al journal
#     y además se instala un logrotate explícito.
#
#  4) El binario "de emergencia" se bajaba de un repo de terceros sin verificar
#     que fuera un ELF real. AHORA se valida cabecera ELF + respuesta a --version.
#
#  5) El Watchdog lanzaba una SEGUNDA instancia en `screen` cuando el servicio
#     "se caía" -> dos procesos peleando por el mismo puerto. AHORA un único
#     supervisor (systemd, Restart=on-failure) y el watchdog solo hace restart.
#
#  Uso:  kraker badvpn
# ============================================================================

SOURCE_DIR="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
[[ -f "$SOURCE_DIR/../lib/common.sh" ]] && source "$SOURCE_DIR/../lib/common.sh"

PORTS=(7100 7200 7300)
UNIT="kraker-udp.service"

# ---- validar binario: existe, ejecutable, es ELF y responde --version ----
badvpn_ok() {
    local b=${1:-/usr/bin/badvpn-udpgw}
    [[ -x "$b" ]] || return 1
    head -c4 "$b" 2>/dev/null | grep -q $'\x7fELF' || return 1
    "$b" --version 2>&1 | grep -qi "badvpn" || return 1
    return 0
}

install_badvpn() {
    msg_header "BADVPN · INSTALACIÓN"

    if badvpn_ok /usr/bin/badvpn-udpgw || badvpn_ok /usr/local/bin/badvpn-udpgw; then
        ok "BadVPN ya está instalado y verificado"
        [[ -x /usr/bin/badvpn-udpgw ]] || ln -sf /usr/local/bin/badvpn-udpgw /usr/bin/badvpn-udpgw
        return 0
    fi

    info "Instalando toolchain de compilación..."
    install_deps cmake make gcc wget tar build-essential libssl-dev pkg-config || return 1
    export DEBIAN_FRONTEND=noninteractive


    info "Compilando BadVPN 1.999.130 (compatible con tu kernel)..."
    local tmp; tmp=$(mktemp -d)
    pushd "$tmp" >/dev/null || return 1
    if wget -q --timeout=60 --tries=3 -O 1.999.130.tar.gz https://codeload.github.com/ambrop72/badvpn/tar.gz/refs/tags/1.999.130 &&
       printf "%s  %s\n" bfd4bbfebd7274bcec792558c9a2fd60e39cd92e04673825ade5d04154766109 1.999.130.tar.gz | sha256sum -c -; then
        tar xzf 1.999.130.tar.gz || { popd >/dev/null; rm -rf "$tmp"; return 1; }
        cd badvpn-1.999.130 || { popd >/dev/null 2>&1 || true; rm -rf "$tmp"; return 1; }
        mkdir -p build && cd build || { popd >/dev/null 2>&1 || true; rm -rf "$tmp"; return 1; }
        local blog="/var/log/kraker-badvpn-build.log"
        : > "$blog"
        info "cmake (log: $blog)..."
        cmake .. -DBUILD_NOTHING_BY_DEFAULT=1 -DBUILD_UDPGW=1 \
                 -DCMAKE_C_FLAGS="-Wno-error" -DCMAKE_CXX_FLAGS="-Wno-error" >>"$blog" 2>&1 || { tail -n 15 "$blog" >&2; popd >/dev/null; rm -rf "$tmp"; return 1; }
        info "Compilando con $(nproc) core(s)... puede tardar 3-10 min. NO cerrar la sesión."
        make -j2 >>"$blog" 2>&1 && make install >>"$blog" 2>&1 || { popd >/dev/null; rm -rf "$tmp"; return 1; }
        if badvpn_ok /usr/local/bin/badvpn-udpgw; then
            ln -sf /usr/local/bin/badvpn-udpgw /usr/bin/badvpn-udpgw
            ok "BadVPN compilado correctamente"
            popd >/dev/null 2>&1 || true
            rm -rf "$tmp"
            return 0
        fi
    fi
    popd >/dev/null 2>&1 || true
    rm -rf "$tmp"

    err "No se pudo compilar BadVPN. Últimas líneas del log:"
    tail -n 12 /var/log/kraker-badvpn-build.log 2>/dev/null | sed 's/^/     /' 
    info "Revisa el log antes de recompilar."
    return 1
}

create_service() {
    msg_header "BADVPN · SERVICIO SYSTEMD"
    cat > "/etc/systemd/system/$UNIT" <<'EOF'
[Unit]
Description=KRAKER - BadVPN udpgw (UDP sobre TCP, 7100-7300)
After=network-online.target
Wants=network-online.target
StartLimitIntervalSec=60
StartLimitBurst=5

[Service]
Type=simple
DynamicUser=yes
NoNewPrivileges=yes
PrivateTmp=yes
ProtectSystem=strict
ProtectHome=yes
# udpgw encapsula UDP dentro de TCP: se conecta por TCP, no por UDP.
# --client-socket-sndbuf 128K evita el buffer de 1MB por cliente que
# provoca ráfagas y ping inestable (default de badvpn es 1MB).
ExecStart=/usr/bin/badvpn-udpgw \
    --listen-addr 127.0.0.1:7100 \
    --listen-addr 127.0.0.1:7200 \
    --listen-addr 127.0.0.1:7300 \
    --max-clients 500 \
    --client-socket-sndbuf 131072

# Supervisor único: nada de lanzar instancias en screen.
Restart=on-failure
RestartSec=3
# Log al journal (con rotación nativa) en vez de un archivo que crece sin fin
StandardOutput=journal
StandardError=journal
LimitNOFILE=65535
# OJO: se elimina Nice=-20 y CPUSchedulingPolicy=fifo -> en OpenVZ/LXC
# el kernel los deniega y systemd deja la unidad en "failed".

[Install]
WantedBy=multi-user.target
EOF

    # Rotación explícita por si alguien vuelve a usar archivo
    cat > /etc/logrotate.d/kraker-udp <<'EOF'
/var/log/kraker-udp.log {
    weekly
    rotate 3
    compress
    missingok
    notifempty
    copytruncate
}
EOF

    persistent_unit kraker-udp
}

open_firewall() {
    info "BadVPN escucha solo en loopback; para acceso remoto usa reenvío SSH autenticado."
    info "Si v3.3 GAMING abrió los puertos en firewall, revisa esas reglas manualmente."
}
verify() {
    msg_header "BADVPN · VERIFICACIÓN REAL"
    local p pid attempt
    for attempt in 1 2 3 4 5; do
        pid=$(systemctl show -p MainPID --value "$UNIT")
        if [[ "$pid" =~ ^[1-9][0-9]*$ ]] && systemctl is-active --quiet "$UNIT"; then
            for p in "${PORTS[@]}"; do
                ss -Hltnp "sport = :$p" | grep -qF "pid=$pid," || break
                if [[ "$p" == "${PORTS[-1]}" ]]; then
                    python3 "$SOURCE_DIR/../lib/udpgw_check.py" "${PORTS[@]}"
                    return $?
                fi
            done
        fi
        sleep 1
    done
    journalctl -u "$UNIT" -n 15 --no-pager >&2
    err "BadVPN no posee todos los puertos TCP esperados."
    return 1
}

main() {
    msg_header "UDP GAMING · BADVPN (v3.3 GAMING)"
    check_root
    [[ ${1:-} != --check ]] || { verify; return $?; }
    if [[ ${1:-} == --benchmark ]]; then
        python3 "$SOURCE_DIR/../lib/udpgw_check.py" --samples 5 "${PORTS[@]}"
        return $?
    fi
    local active=0 backup path="/etc/systemd/system/$UNIT" enabled=0
    systemctl is-active --quiet "$UNIT" && active=1
    systemctl is-enabled --quiet "$UNIT" && enabled=1
    if (( active )) && [[ ${1:-} != --reconfigure ]]; then
        verify || return 1
        info "Servicio activo conservado. Para aplicar cambios en ventana de mantenimiento: kraker badvpn --reconfigure"
        return 0
    fi
    if (( active )); then warn "Reconfigurar cortará conexiones UDP existentes."; fi
    for p in "${PORTS[@]}"; do
        if port_tcp "$p" && ! unit_port "$UNIT" "$p"; then err "Puerto $p ocupado por otro proceso"; return 1; fi
    done
    install_badvpn || return 1
    ensure_dirs
    backup=$(mktemp -d "$KRAKER_STATE_DIR/badvpn.XXXXXXXX") || return 1
    if [[ -e "$path" ]]; then cp -a "$path" "$backup/unit" || return 1; fi
    if ! { create_service && verify; }; then
        err "Fallo de configuración; restaurando unidad anterior."
        systemctl disable --now "$UNIT" || true
        if [[ -e "$backup/unit" ]]; then cp -a "$backup/unit" "$path" || return 1; else rm -f "$path"; fi
        systemctl daemon-reload || return 1
        if (( enabled )); then systemctl enable "$UNIT" || return 1; fi
        if (( active )); then systemctl start "$UNIT" || err "No se pudo restaurar servicio; revisa journal."; fi
        return 1
    fi
    open_firewall
    echo -e "\n${BARRA}"
    echo -e "  Gestión: ${CYAN}systemctl status kraker-udp${NC}"
    echo -e "  Logs:    ${CYAN}journalctl -u kraker-udp -f${NC}"
    [[ ${1:-} == --yes ]] || pause_enter
    return 0
}

main "$@"
exit $?
