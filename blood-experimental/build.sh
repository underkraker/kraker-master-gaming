#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
blood_bin=${BLOOD_BIN:-blood}
if ! command -v "$blood_bin" >/dev/null 2>&1; then
    echo "Falta Blood 0.0.30. Ejecuta bash toolchain.sh primero." >&2
    exit 1
fi
version=$("$blood_bin" --version)
if [[ $version != "blood 0.0.30 "* ]]; then
    echo "Se requiere Blood 0.0.30: $version" >&2
    exit 1
fi
cc=${BLOOD_CC:-clang}
if ! command -v "$cc" >/dev/null 2>&1; then
    echo "Falta Clang. Instala clang 16 o posterior, o configura BLOOD_CC." >&2
    exit 1
fi
"$blood_bin" check
"$blood_bin" test --engine vm
"$blood_bin" test --engine native
"$blood_bin" lint
"$blood_bin" build -o kraker-blood
echo "Compilado. Ejecuta ./kraker-blood status o ./kraker-blood probe"
