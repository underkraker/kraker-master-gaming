#!/bin/bash
source "$(dirname "$(readlink -f "$0")")/../lib/common.sh"
check_root
ports=(80 143 442)
for p in "${ports[@]}"; do
    if port_tcp "$p" && ! unit_port dropbear "$p"; then
        err "TCP $p ocupado por $(port_owner "$p"). No se detendrá ningún servicio."
        exit 1
    fi
done
install_deps dropbear ufw || exit 1
mapfile -t ssh < <(ssh_ports | sort -nu)
persist_ports tcp "${ssh[@]}" || exit 1
for p in "${ports[@]}"; do
    if port_tcp "$p" && ! unit_port dropbear "$p"; then err "Puerto $p ocupado."; exit 1; fi
done
ensure_dirs
if systemctl is-active --quiet dropbear.socket; then
    err "Dropbear usa activación por socket: requiere migración manual."; exit 1
fi
backup=$(mktemp -d "$KRAKER_STATE_DIR/dropbear.XXXXXXXX") || exit 1
[[ ! -f /etc/default/dropbear ]] || cp -a /etc/default/dropbear "$backup/" || exit 1
cat > /etc/default/dropbear <<'CONF'
NO_START=0
DROPBEAR_PORT=80
DROPBEAR_EXTRA_ARGS="-w -p 143 -p 442"
CONF
if ! persistent_unit dropbear; then
    [[ ! -f "$backup/dropbear" ]] || cp -a "$backup/dropbear" /etc/default/dropbear
    err "Fallo de Dropbear; revisa journalctl -u dropbear."
    exit 1
fi
for p in "${ports[@]}"; do unit_port dropbear "$p" || { err "Dropbear no posee $p"; exit 1; }; done
persist_ports tcp "${ports[@]}" || exit 1
ok "Dropbear verificado; root deshabilitado en Dropbear (OpenSSH no se modifica)."
