#!/usr/bin/env bash
# Instala el compilador SOLO dentro de esta copia, sin tocar el sistema.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
case "$(uname -s):$(uname -m)" in
    Linux:x86_64)
        asset=blood-0.0.30-linux-x86_64.tar.gz
        sha=634709a5df3dcea0b6922ad6d48c426cfe92987f1457c4a13e678ab4915cf1ab
        ;;
    *)
        echo "Este instalador experimental solo se ha probado en Linux x86_64." >&2
        exit 1 ;;
esac
if [[ -e .blood-toolchain || -L .blood-toolchain ]]; then
    echo "Ya existe .blood-toolchain. No se sobrescribira." >&2
    exit 1
fi
tmp=$(mktemp -d ./.blood-download.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
curl --proto '=https' --proto-redir '=https' -fL --retry 2 --connect-timeout 15 \
    "https://github.com/anomalyco/blood/releases/download/v0.0.30/$asset" -o "$tmp/$asset"
printf '%s  %s\n' "$sha" "$tmp/$asset" | sha256sum -c -
mkdir "$tmp/toolchain"
tar -xzf "$tmp/$asset" -C "$tmp/toolchain" --no-same-owner --no-same-permissions
test -x "$tmp/toolchain/blood"
mv -T -- "$tmp/toolchain" .blood-toolchain
.blood-toolchain/blood --version
echo 'Ahora: BLOOD_BIN=./.blood-toolchain/blood bash build.sh'
