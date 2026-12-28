#!/usr/bin/env bash
# „Kennenlernen“ mit zwei Wegwerf-Konten in zwei Programmen gegen den lokalen
# Synapse aus scripts/calltest.sh. Aufruf: scripts/dating_pair.sh
set -euo pipefail
cd "$(dirname "$0")/.."
flutter build linux --debug -t integration_test/dating_pair_test.dart
DATING_DIR="$(mktemp -d)"
export DATING_DIR
trap 'rm -rf "$DATING_DIR"' EXIT
pids=()
for role in nora olaf; do
  DATING_ROLE=$role timeout "${DATING_LIMIT:-300}" xvfb-run -a \
    build/linux/x64/debug/bundle/messenger >"/tmp/dating-$role.log" 2>&1 &
  pids+=($!)
done
for _ in $(seq "${DATING_LIMIT:-300}"); do
  [ -e "$DATING_DIR/Nora.ok" ] && [ -e "$DATING_DIR/Olaf.ok" ] && break
  grep -qs 'EXCEPTION CAUGHT\|\[E\]' /tmp/dating-nora.log /tmp/dating-olaf.log && break
  sleep 1
done
kill "${pids[@]}" 2>/dev/null || true
grep -h 'SCHRITT\|BESTANDEN' /tmp/dating-nora.log /tmp/dating-olaf.log || true
[ -e "$DATING_DIR/Nora.ok" ] && [ -e "$DATING_DIR/Olaf.ok" ]
