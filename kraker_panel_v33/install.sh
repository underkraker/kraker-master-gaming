#!/bin/bash
# KRAKER MASTER v3.3 GAMING — instalación local verificable, sin autodescarga.
set -euo pipefail
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
src=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
target=/opt/kraker
yes=0; provision=0; check=0
for arg in "$@"; do
    case "$arg" in
        --yes|-y|--panel-only) [[ "$arg" == --panel-only ]] || yes=1 ;;
        --provision) provision=1 ;;
        --check) check=1 ;;
        *) echo "Opción desconocida: $arg" >&2; exit 2 ;;
    esac
done
[[ -d "$src/modules" && -f "$src/tests/check.py" ]] || { echo "Extrae el paquete completo antes de instalar."; exit 1; }
python3 "$src/tests/check.py" "$src"
(( check )) && exit 0
(( EUID == 0 )) || { echo "Ejecuta con sudo."; exit 1; }
command -v apt-get >/dev/null
[[ "$src" != "$target" && ! -L "$target" ]] || { echo "Instala desde una carpeta de extracción independiente."; exit 1; }
if (( ! yes )); then
    read -r -p "Instalar solo archivos del panel (sin reiniciar servicios ni firewall) [s/N]: " ans || exit 1
    [[ ${ans,,} == s ]] || exit 0
fi
install -d -m 700 /etc/kraker /var/log/kraker
exec 9>/etc/kraker/install.lock
flock -n 9 || { echo "Otra instalación activa."; exit 1; }
if [[ ! -e /etc/kraker/users.db ]]; then install -m 600 /dev/null /etc/kraker/users.db; fi
chmod 600 /etc/kraker/users.db
# Respaldo de código y base (esta última puede contener contraseñas antiguas).
backup=$(mktemp -d /opt/kraker-backup.XXXXXXXX)
cp -a /etc/kraker "$backup/state"
stage=$(mktemp -d /opt/kraker-stage.XXXXXXXX)
trap 'rm -rf -- "$stage"' EXIT
cp -a "$src"/{lib,modules,tests,menu.sh,install.sh,README.md,AUDITORIA.md} "$stage/"
chown -R root:root "$stage"
chmod -R go-w "$stage"
chmod 755 "$stage" "$stage/menu.sh" "$stage/install.sh" "$stage"/modules/*.sh
touch "$stage/.installed"
if [[ -e "$target" ]]; then mv -- "$target" "$backup/code"; fi
if ! mv -- "$stage" "$target"; then
    [[ ! -d "$backup/code" ]] || mv -- "$backup/code" "$target"
    exit 1
fi
if [[ -e /usr/local/bin/kraker && ! -L /usr/local/bin/kraker ]]; then
    echo "Comando existente no sobrescrito; ejecuta /opt/kraker/menu.sh." >&2
else
    ln -sfn "$target/menu.sh" /usr/local/bin/kraker
fi
echo "KRAKER MASTER v3.3 GAMING instalado. Respaldo privado: $backup"
echo "No se tocaron servicios, cron ni firewall. Revisa AUDITORIA.md antes de activar módulos."
if (( provision )); then
    bash "$target/modules/quickstart.sh" --yes
fi
