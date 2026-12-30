#!/bin/bash
source "$(dirname "$(readlink -f "$0")")/../lib/common.sh"
check_root
install_deps fail2ban || exit 1
conf=/etc/fail2ban/jail.d/99-kraker.local
install -d /etc/fail2ban/jail.d
backup=$(mktemp -d "$KRAKER_STATE_DIR/fail2ban.XXXXXXXX") || exit 1
[[ ! -f "$conf" ]] || cp -a "$conf" "$backup/"
ports=$(ssh_ports | sort -nu | paste -sd, -)
cat > "$conf" <<CONF
[sshd]
enabled = true
port = $ports
backend = systemd
maxretry = 4
bantime = 3600
CONF
if systemctl is-active --quiet dropbear; then
cat >> "$conf" <<'CONF'
[dropbear]
enabled = true
port = 80,143,442
backend = systemd
maxretry = 4
CONF
fi
if ! fail2ban-client -t; then
    if [[ -f "$backup/99-kraker.local" ]]; then cp -a "$backup/99-kraker.local" "$conf"; else rm -f "$conf"; fi
    exit 1
fi
persistent_unit fail2ban && fail2ban-client status
