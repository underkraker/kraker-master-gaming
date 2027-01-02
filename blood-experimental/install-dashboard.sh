#!/usr/bin/env bash
# Actualiza solo la interfaz del panel v3.3 conocido. Sin servicios ni red.
set -euo pipefail
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
src=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
target=/opt/kraker
lock=/etc/kraker/install.lock
original=a8342ab4ea260d5680b89f4219d5c56c64820006fdbe8a883e1a6d22a675cd21
previous=c6437279b01294c9f35aceb34562064cb32a80d983e493fcc751b4fd424c3ef0
pro=42e7dca12b232111b6d8a2606d5d8c0f2add7f233586084e1b1e0317e04d7157
modified=a1742b600dcaceaf74d6da25b9f398f8d4288d0a266276337d0cd274ff006bc3

die() { echo "ERROR: $*" >&2; exit 1; }
hash() { sha256sum -- "$1" | cut -d ' ' -f 1; }
safe_file() { [[ -f "$1" && ! -L "$1" ]]; }

case "${1:-}" in
    ''|--check|--revert) ;;
    *) die "Uso: bash install-dashboard.sh [--check|--revert]" ;;
esac
[[ $# -le 1 ]] || die "Demasiados argumentos."
if [[ ${1:-} != --revert ]]; then
    safe_file "$src/menu-dashboard.sh" || die "Falta menu-dashboard.sh."
    [[ $(hash "$src/menu-dashboard.sh") == "$modified" ]] || die "El menú descargado no coincide."
    bash -n "$src/menu-dashboard.sh"
    safe_file "$src/kraker-blood" && [[ -x "$src/kraker-blood" ]] || die "Compila Blood con build.sh primero."
    "$src/kraker-blood" status
    "$src/kraker-blood" stats 3 100 200 300 | grep -F 'OK 3/3' >/dev/null || die "Prueba básica de Blood fallida."
    if [[ ${1:-} == --check ]]; then
        echo "Archivos y ejecutable comprobados; no se modificó el panel."
        exit 0
    fi
fi

(( EUID == 0 )) || die "Ejecuta como root (sudo bash install-dashboard.sh)."
[[ -d "$target" && ! -L "$target" && -d "$(dirname "$lock")" ]] || die "No se encontró el panel v3.3."
[[ -d "$target/lib" && -f "$target/lib/common.sh" && -d "$target/modules" ]] || die "Panel incompleto."
[[ ! -L "$lock" ]] || die "Ruta de bloqueo inesperada."
exec 9>"$lock"
flock -n 9 || die "Otra instalación de KRAKER está activa."
menu="$target/menu.sh"
backup="$target/.menu-before-blood.sh"
bin="$target/kraker-blood"
safe_file "$menu" || die "El menú instalado no es un archivo normal."
current=$(hash "$menu")
stage=$(mktemp -d "$target/.blood-stage.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT

if [[ ${1:-} == --revert ]]; then
    if [[ $current == "$original" ]]; then
        echo "El menú original ya está activo."
        exit 0
    fi
    [[ $current == "$modified" || $current == "$previous" || $current == "$pro" ]] || die "Menú personalizado; no se sobrescribe."
    safe_file "$backup" && [[ $(hash "$backup") == "$original" ]] || die "Respaldo inválido; no se modifica nada."
    install -m 755 "$backup" "$stage/menu.sh"
    mv -T -- "$stage/menu.sh" "$menu"
    echo "Menú original restaurado. El ejecutable Blood permanece disponible."
    exit 0
fi

[[ $current == "$original" || $current == "$previous" || $current == "$pro" || $current == "$modified" ]] || die "Este menú no corresponde al v3.3 publicado; no se sobrescribe."
if [[ -e "$backup" || -L "$backup" ]]; then
    safe_file "$backup" && [[ $(hash "$backup") == "$original" ]] || die "Respaldo preexistente inválido."
elif [[ $current == "$original" ]]; then
    install -m 700 "$menu" "$stage/backup.sh"
    mv -T -- "$stage/backup.sh" "$backup"
else
    die "El menú Blood existe sin su respaldo original."
fi
if [[ -e "$bin" || -L "$bin" ]]; then
    safe_file "$bin" && cmp -s "$src/kraker-blood" "$bin" || die "Ya existe otro ejecutable Blood; no se sobrescribe."
else
    install -m 755 "$src/kraker-blood" "$stage/kraker-blood"
    mv -T -- "$stage/kraker-blood" "$bin"
fi
install -m 755 "$src/menu-dashboard.sh" "$stage/menu.sh"
mv -T -- "$stage/menu.sh" "$menu"
echo "Dashboard GAMING PRO actualizado. Ejecuta kraker y elige [14] Diagnóstico Blood."
echo "Revertir menú: bash install-dashboard.sh --revert"
