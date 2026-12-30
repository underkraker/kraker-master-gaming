#!/bin/bash
source "$(dirname "$(readlink -f "$0")")/../lib/common.sh"
check_root
umask 077
ensure_dirs
exec 8>"$KRAKER_STATE_DIR/users.lock"
flock -n 8 || { err "Gestión de usuarios ocupada."; exit 1; }
valid_name() { [[ "$1" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]]; }
# Validación de identidad: solo usuarios registrados por v3.3 GAMING, UID no privilegiado.
managed() {
    valid_name "$1" && [[ "$2" =~ ^[0-9]{1,9}$ ]] && (( 10#$2 >= 1000 )) &&
        [[ "$(id -u "$1" 2>/dev/null)" == "$2" ]] &&
        ! id -nG "$1" | grep -qwE 'sudo|wheel|adm|docker|lxd|root|disk'
}
rewrite_db() {
    local tmp
    tmp=$(mktemp "$KRAKER_STATE_DIR/users.XXXXXXXX") || return 1
    awk -F'|' -v u="$1" '$1!=u' "$KRAKER_USER_DB" > "$tmp" && mv "$tmp" "$KRAKER_USER_DB" || { rm -f "$tmp"; return 1; }
}
add_user() {
    local u pw days limit exp uid
    read -r -p "Usuario: " u || return 1
    valid_name "$u" && ! id "$u" >/dev/null 2>&1 && ! grep -q "^$u|" "$KRAKER_USER_DB" || { err "Nombre inválido o existente"; return 1; }
    read -rs -p "Contraseña (ENTER genera una): " pw || return 1
    echo
    [[ -n "$pw" ]] || pw=$(openssl rand -hex 16) || return 1
    [[ ${#pw} -ge 12 && "$pw" != *:* && "$pw" != *'|'* && ! "$pw" =~ [[:cntrl:]] ]] || { err "Mínimo 12 caracteres; sin : | ni controles."; return 1; }
    read -r -p "Días [30]: " days || return 1; days=${days:-30}
    read -r -p "Límite orientativo de TTY [2]: " limit || return 1; limit=${limit:-2}
    [[ "$days" =~ ^[1-9][0-9]{0,3}$ && "$limit" =~ ^[1-9][0-9]?$ ]] || return 1
    exp=$(date -d "+$days days" +%F) || return 1
    # Shell interactiva se conserva por compatibilidad, pero requiere aprobación expresa.
    warn "Esta cuenta tendrá shell Bash y acceso SSH; no es una cuenta aislada solo para túnel."
    read -r -p "¿Crear cuenta Linux? [s/N] " ans || return 1
    [[ ${ans,,} == s ]] || return 0
    useradd -m -s /bin/bash -e "$exp" "$u" || return 1
    if ! printf '%s:%s\n' "$u" "$pw" | chpasswd; then userdel "$u"; return 1; fi
    uid=$(id -u "$u") || return 1
    if ! printf '%s|-|%s|%s|%s\n' "$u" "$exp" "$limit" "$uid" >> "$KRAKER_USER_DB"; then
        usermod -L "$u"; return 1
    fi
    printf 'Usuario: %s\nContraseña (solo esta vez): %s\nExpira: %s\n' "$u" "$pw" "$exp"
}
list_users() {
    awk -F'|' 'NF>=4{printf "%-18s exp:%s límite TTY:%s %s\n",$1,$3,$4,($5==""?"(legado)":"")}' "$KRAKER_USER_DB"
}
delete_user() {
    local u uid ans
    list_users
    read -r -p "Usuario a eliminar: " u || return 1
    valid_name "$u" || return 1
    uid=$(awk -F'|' -v u="$u" '$1==u {print $5}' "$KRAKER_USER_DB")
    managed "$u" "$uid" || { err "Cuenta ajena/legada o privilegiada: no se eliminará automáticamente."; return 1; }
    read -r -p "Escribe ELIMINAR para confirmar: " ans || return 1
    [[ "$ans" == ELIMINAR ]] || return 0
    userdel "$u" || { err "No se pudo borrar; conserva registro."; return 1; }
    rewrite_db "$u" && ok "Cuenta eliminada (home conservado)"
}
clean_expired() {
    local u pw exp limit uid today count=0
    today=$(date +%F)
    # El vencimiento de Linux ya impide nuevas sesiones. No matar procesos.
    while IFS='|' read -r u pw exp limit uid; do
        [[ "$exp" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ && "$exp" < "$today" ]] || continue
        managed "$u" "$uid" || continue
        usermod -L "$u" && ((count+=1))
    done < "$KRAKER_USER_DB"
    printf 'Cuentas vencidas bloqueadas: %s (sin eliminar datos)\n' "$count"
}
# Eliminar contraseñas en claro de la DB al entrar, no alterar identidades.
tmp=$(mktemp "$KRAKER_STATE_DIR/users.XXXXXXXX") || exit 1
awk -F'|' 'BEGIN{OFS=FS} NF>=4{$2="-"} {print}' "$KRAKER_USER_DB" > "$tmp" && mv "$tmp" "$KRAKER_USER_DB" || exit 1
[[ ${1:-} != --clean ]] || { clean_expired; exit $?; }
while true; do
    echo "1) Crear  2) Eliminar  3) Listar  4) Bloquear vencidos  0) Volver"
    read -r -p "Opción: " ans || exit 0
    case "$ans" in
        1) add_user ;; 2) delete_user ;; 3) list_users ;; 4) clean_expired ;; 0|00) exit 0 ;;
    esac
done
