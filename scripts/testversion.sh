#!/usr/bin/env bash
# Stellt aus den Artefakten der CI die Dateien einer Testversion zusammen.
# Aufruf: scripts/testversion.sh <Ordner der Artefakte> <Zielordner>
set -euo pipefail

from=${1:?Ordner der Artefakte fehlt}
to=${2:?Zielordner fehlt}
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$to"
to=$(cd "$to" && pwd)

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

[ -f "$from/windows-testversion/messenger.exe" ] || { echo "Windows-Fassung fehlt" >&2; exit 1; }
cp -R "$from/windows-testversion" "$work/Simul"
cp "$root/LICENSE" "$root/NOTICE" "$work/Simul/"
(cd "$work" && zip -qr "$to/simul-windows.zip" Simul)

cp "$from/linux-testversion/simul-linux.tar.gz" "$to/"
cp "$from"/iphone-testversion/*.ipa "$to/simul-iphone-unsigniert.ipa"

(cd "$to" && sha256sum simul-* >SHA256SUMS.txt && cat SHA256SUMS.txt)
