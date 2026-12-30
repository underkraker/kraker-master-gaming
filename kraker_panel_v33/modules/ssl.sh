#!/bin/bash
source "$(dirname "$(readlink -f "$0")")/../lib/common.sh"
check_root
dir=$(dirname "$(readlink -f "$0")")
cert=/etc/ws_ssl/server.crt
key=/etc/ws_ssl/server.key
configure() {
    local mode=$1 target unit other
    if systemctl is-active --quiet kraker-gateway || systemctl is-active --quiet kraker-ssl; then
        if [[ ${2:-} != --reconfigure ]]; then
            warn "TLS activo. Para no cortar partidas, usa --reconfigure en una ventana de mantenimiento."
            return 1
        fi
    fi
    target=$(detect_target_port) || { err "Sin destino SSH conocido"; return 1; }
    if port_tcp 443 && ! unit_port kraker-gateway 443 && ! unit_port kraker-ssl 443; then
        err "443 ocupado por otro proceso: $(port_owner 443). No se detendrá."; return 1
    fi
    install_deps openssl python3 ufw || return 1
    if [[ "$mode" == stunnel ]]; then install_deps stunnel4 || return 1; fi
    install -d -m 700 /etc/ws_ssl
    if [[ ! -e "$cert" && ! -e "$key" ]]; then
        umask 077
        openssl req -x509 -nodes -newkey rsa:2048 -keyout "$key" -out "$cert" -subj /CN=kraker.local -days 365 || return 1
        warn "Certificado autofirmado: instala confianza explícita o usa un certificado válido."
    fi
    openssl x509 -in "$cert" -noout -checkend 0 || return 1
    [[ "$(openssl x509 -in "$cert" -pubkey -noout)" == "$(openssl pkey -in "$key" -pubout)" ]] || { err "Certificado y clave no coinciden"; return 1; }
    chmod 600 "$key" || return 1
    if [[ "$mode" == python ]]; then
        unit=kraker-gateway; other=kraker-ssl
        execution="/usr/bin/python3 $dir/../lib/gateway.py 443 $cert $key 127.0.0.1 $target"
    else
        unit=kraker-ssl; other=kraker-gateway
        install -d /etc/stunnel
        cat > /etc/stunnel/kraker.conf <<CONF
foreground = yes
cert = $cert
key = $key
sslVersionMin = TLSv1.2
[kraker_ssl]
accept = 443
connect = 127.0.0.1:$target
CONF
        execution="/usr/bin/stunnel4 /etc/stunnel/kraker.conf"
    fi
    cat > "/etc/systemd/system/$unit.service" <<CONF
[Unit]
Description=KRAKER TLS
After=network.target
Conflicts=$other.service
StartLimitIntervalSec=60
StartLimitBurst=5
[Service]
Type=simple
ExecStart=$execution
Environment=KRAKER_ALLOW_OLD_TLS=0
Restart=on-failure
RestartSec=5
NoNewPrivileges=yes
PrivateTmp=yes
ProtectSystem=strict
ProtectHome=yes
[Install]
WantedBy=multi-user.target
CONF
    if systemctl cat "$other" >/dev/null 2>&1; then systemctl disable --now "$other" || return 1; fi
    persistent_unit "$unit" && unit_port "$unit" 443 && persist_ports tcp 443 || return 1
    ok "TLS activo en 443 (mínimo TLS 1.2)"
}
case ${1:-} in
 --auto-python) configure python "${2:-}"; exit $? ;;
 --auto-stunnel) configure stunnel "${2:-}"; exit $? ;;
esac
echo "1) Stunnel TLS  2) Python TLS / payload HTTP heredado y WebSocket /ws  3) Detener TLS propio  4) Estado  0) Volver"
read -r -p "Opción: " ans || exit 0
case "$ans" in
 1|2) 
    mode=python; [[ "$ans" != 1 ]] || mode=stunnel
    if systemctl is-active --quiet kraker-gateway || systemctl is-active --quiet kraker-ssl; then
        read -r -p "Reconfigurar desconectará clientes. ¿Continuar? [s/N] " confirm || exit 1
        [[ ${confirm,,} == s ]] || exit 0
    fi
    configure "$mode" --reconfigure ;;
 3) for u in kraker-ssl kraker-gateway; do systemctl cat "$u" >/dev/null 2>&1 && systemctl disable --now "$u"; done ;;
 4) systemctl status kraker-ssl kraker-gateway --no-pager ;;
 0|00) exit 0 ;;
 *) exit 2 ;;
esac
