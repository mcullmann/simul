#!/usr/bin/env bash
# Packt eine gebaute iOS-App als unsignierte IPA und prueft das Ergebnis.
# Aufruf: scripts/ipa.sh <Pfad zu Runner.app> <Ziel.ipa>
set -euo pipefail

app=${1:?Pfad zu Runner.app fehlt}
ipa=${2:?Zieldatei fehlt}

for file in Info.plist Runner Frameworks/App.framework/App Frameworks/Flutter.framework/Flutter; do
  [ -e "$app/$file" ] || { echo "Unvollstaendige App: $file fehlt in $app" >&2; exit 1; }
done

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/Payload"
# -R mit -P erhaelt symbolische Verknuepfungen in den Frameworks.
cp -RP "$app" "$work/Payload/Runner.app"
rm -f "$ipa"
(cd "$work" && zip -qry app.ipa Payload)
mv "$work/app.ipa" "$ipa"

unzip -tq "$ipa"
ls -lh "$ipa"
