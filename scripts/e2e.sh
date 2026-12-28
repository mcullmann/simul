#!/usr/bin/env bash
# Ende-zu-Ende-Tests unter Linux, jede Datei fuer sich und mit Zeitgrenze.
# Aufruf: scripts/e2e.sh [Datei ...]   (ohne Bildschirm: xvfb-run -a davor)
#
# Warum: `flutter test` startet das Programm angehalten und setzt es dann fort.
# Selten zeichnet Flutter danach nie ein erstes Bild, und der Lauf wartet
# endlos. Nur eine ueberschrittene Zeitgrenze fuehrt zu genau einem zweiten
# Versuch. Ein fehlgeschlagener Test wird nie wiederholt.
set -uo pipefail
cd "$(dirname "$0")/.."

LIMIT="${MESSENGER_E2E_LIMIT:-360}"
if [ $# -gt 0 ]; then files=("$@"); else files=(integration_test/*_test.dart); fi

# Der erste Bau dauert am laengsten und zaehlt nicht zur Zeitgrenze.
flutter build linux --debug -t "${files[0]}" || exit 1

run() {
  timeout -k 10 "$LIMIT" flutter test "$1" -d linux
  local code=$?
  # `timeout` beendet nur flutter, nicht das gestartete Programm.
  if [ $code -eq 124 ] || [ $code -eq 137 ]; then
    pkill -f "^$PWD/build/linux/.*/debug/bundle/messenger" || true
    return 124
  fi
  return $code
}

failed=()
for file in "${files[@]}"; do
  echo "== $file"
  run "$file"
  code=$?
  if [ $code -eq 124 ]; then
    echo "::warning::$file nach $LIMIT Sekunden abgebrochen, zweiter und letzter Versuch"
    run "$file"
    code=$?
  fi
  [ $code -eq 0 ] || failed+=("$file")
done

if [ ${#failed[@]} -gt 0 ]; then
  echo "::error::Fehlgeschlagen: ${failed[*]}"
  exit 1
fi
