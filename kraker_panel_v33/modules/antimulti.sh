#!/bin/bash
source "$(dirname "$(readlink -f "$0")")/../lib/common.sh"
check_root
# Las TTY no representan túneles SSH sin terminal; nunca matar sesiones con esta métrica.
run_check() {
    [[ -f "$KRAKER_USER_DB" ]] || return 0
    local user pass exp limit uid n
    while IFS='|' read -r user pass exp limit uid; do
        [[ "$user" =~ ^[a-z_][a-z0-9_-]{0,31}$ && "$limit" =~ ^[1-9][0-9]?$ ]] || continue
        n=$(ps -u "$user" -o tty= 2>/dev/null | awk '$1!="?"{print $1}' | sort -u | wc -l)
        (( n <= limit )) || printf '%s: %s TTY, umbral %s (solo alerta)\n' "$user" "$n" "$limit"
    done < "$KRAKER_USER_DB"
}
run_check
echo "Modo diagnóstico: no mide IPs ni túneles sin TTY; no se cortan sesiones."
