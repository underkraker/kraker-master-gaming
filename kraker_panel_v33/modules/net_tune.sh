#!/bin/bash
# Configura solo BBR; conserva el resto de ajustes de red del administrador.
set -e
conf=/etc/sysctl.d/99-kraker-bbr.conf
load=/etc/modules-load.d/kraker-bbr-v2.conf
state=/etc/kraker/bbr.previous
key=net.ipv4.tcp_congestion_control
current() { sysctl -n "$key"; }
available() { sysctl -n net.ipv4.tcp_available_congestion_control; }
case ${1:-apply} in
    --status|status)
        printf 'Congestión activa: %s\nAlgoritmos cargados: %s\nKernel: %s\n' "$(current)" "$(available)" "$(uname -r)"
        printf "Qdisc predeterminado: %s\n" "$(sysctl -n net.core.default_qdisc 2>/dev/null || echo desconocido)"
        command -v tc >/dev/null && tc qdisc show
        exit 0 ;;
esac
(( EUID == 0 )) || { echo 'Se requiere root.' >&2; exit 1; }
case ${1:-apply} in
    --revert)
        [[ -f $state ]] || { echo 'No hay un respaldo de BBR creado por este instalador; no se tocarán ajustes anteriores.' >&2; exit 1; }
        previous=$(cat "$state")
        [[ "$previous" =~ ^[a-zA-Z0-9_]+$ ]] || exit 1
        sysctl -w "$key=$previous"
        rm -f -- "$conf" "$load" "$state"
        echo 'Restaurado el algoritmo previo.'; exit 0 ;;
    apply) ;;
    *) echo 'Uso: kraker bbr [--status|--revert]' >&2; exit 1 ;;
esac
if [[ ! -d /sys/module/tcp_bbr ]] && ! available | grep -qw bbr; then
    modprobe tcp_bbr || true
fi
if ! available | grep -qw bbr; then
    echo "BBR no disponible o no permitido por el proveedor. Se conserva $(current)." >&2
    exit 2
fi
mkdir -p /etc/kraker
previous=$(current)
if [[ "$previous" == bbr && ! -f "$state" ]]; then
    echo "BBR ya activo; no se sobrescribe configuración del administrador."
    exit 0
fi
if [[ ! -f $state ]]; then
    if [[ -e $conf || -e $load ]]; then echo 'Ya existe una configuración BBR no registrada; no se sobrescribe.' >&2; exit 1; fi
    (umask 077; printf '%s\n' "$previous" > "$state")
fi
sysctl -w "$key=bbr"
[[ $(current) == bbr ]]
printf '%s = bbr\n' "$key" > "$conf"
if [[ -d /sys/module/tcp_bbr ]] && command -v modinfo >/dev/null && modinfo -F filename tcp_bbr 2>/dev/null | grep -q '\.ko'; then
    printf 'tcp_bbr\n' > "$load"
fi
echo 'BBR activo. No se modificaron sysctl ajenos ni los límites de systemd.'
