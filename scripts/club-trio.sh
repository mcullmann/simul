#!/usr/bin/env bash
# Prueft den Bereich Verein mit drei Konten, die gleichzeitig angemeldet sind.
# Braucht den Testserver aus scripts/calltest.sh und die Pakete fuer den
# Linux-Build. Laeuft nur gegen 127.0.0.1.
set -euo pipefail
cd "$(dirname "$0")/.."

flutter build linux --debug -t integration_test/club_trio.dart
CLUB_DIR="$(mktemp -d)"
trap 'rm -rf "$CLUB_DIR"' EXIT
export CLUB_DIR CLUB_STAMP="$(date +%s%N)"
bundle="build/linux/x64/debug/bundle/messenger"

declare -A pids
for role in lead coach parent; do
  CLUB_ROLE=$role xvfb-run -a "$bundle" >"$CLUB_DIR/$role.log" 2>&1 &
  pids[$role]=$!
done
# Das Programm endet nach dem Test nicht von selbst.
failed=0
for role in lead coach parent; do
  for _ in $(seq 480); do
    grep -qE 'All tests passed|Some tests failed' "$CLUB_DIR/$role.log" && break
    kill -0 "${pids[$role]}" 2>/dev/null || break
    sleep 1
  done
  grep -E 'TRIO|All tests|Some tests|Expected|Actual|Exception|Zeit abgelaufen|gescheitert' \
    "$CLUB_DIR/$role.log" || true
  grep -q 'All tests passed' "$CLUB_DIR/$role.log" || failed=1
done
for role in lead coach parent; do
  pkill -P "${pids[$role]}" 2>/dev/null || true
done
exit "$failed"
