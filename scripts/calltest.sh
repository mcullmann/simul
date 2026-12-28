#!/usr/bin/env bash
# Wegwerf-Umgebung fuer Anruf-Tests: Synapse, LiveKit und ein Test-Zugangsdienst.
# Nur an 127.0.0.1 gebunden, ohne Federation, Daten nur im Container.
# Die Schluessel hier sind feste Testwerte ohne Wert ausserhalb dieser Umgebung.
# Aufruf: scripts/calltest.sh start|stop
set -euo pipefail

SYNAPSE="${MESSENGER_CALLTEST_SYNAPSE:-messenger-calltest-synapse}"
LIVEKIT="${MESSENGER_CALLTEST_LIVEKIT:-messenger-calltest-livekit}"
SYNAPSE_IMAGE="${MESSENGER_CALLTEST_SYNAPSE_IMAGE:-matrixdotorg/synapse:v1.167.1}"
LIVEKIT_IMAGE="${MESSENGER_CALLTEST_LIVEKIT_IMAGE:-livekit/livekit-server:v1.14.1}"
HS_PORT="${MESSENGER_CALLTEST_HS_PORT:-6168}"
LK_PORT="${MESSENGER_CALLTEST_LK_PORT:-7880}"
TOKEN_PORT="${MESSENGER_CALLTEST_TOKEN_PORT:-6169}"
HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="${MESSENGER_CALLTEST_DIR:-${TMPDIR:-/tmp}/messenger-calltest}"

case "${1:-}" in
  start)
    mkdir -p "$WORK"
    cat > "$WORK/homeserver.yaml" <<YAML
server_name: matrix.test
pid_file: /tmp/homeserver.pid
listeners:
  - port: ${HS_PORT}
    bind_addresses: ['127.0.0.1']
    type: http
    tls: false
    resources:
      - names: [client, openid]
database:
  name: sqlite3
  args:
    database: /tmp/homeserver.db
media_store_path: /tmp/media
signing_key_path: /tmp/signing.key
log_config: /data/log.yaml
report_stats: false
# Ohne diese Regel nimmt Synapse nichts ins oeffentliche Verzeichnis auf.
room_list_publication_rules: [{action: allow}]
enable_registration: true
enable_registration_without_verification: true
registration_shared_secret: nur-ein-testwert
macaroon_secret_key: nur-ein-testwert
form_secret: nur-ein-testwert
trusted_key_servers: []
federation_domain_whitelist: []
max_event_delay_duration: 24h
experimental_features:
  msc4143_enabled: true
matrix_rtc:
  transports:
    - type: m.livekit
      url: ws://127.0.0.1:${LK_PORT}
      livekit_service_url: http://127.0.0.1:${TOKEN_PORT}
    - type: livekit
      url: ws://127.0.0.1:${LK_PORT}
      livekit_service_url: http://127.0.0.1:${TOKEN_PORT}
  advertise_msc4195_stable: true
rc_message: {per_second: 1000, burst_count: 1000}
rc_registration: {per_second: 1000, burst_count: 1000}
rc_login:
  address: {per_second: 1000, burst_count: 1000}
  account: {per_second: 1000, burst_count: 1000}
  failed_attempts: {per_second: 1000, burst_count: 1000}
rc_joins:
  local: {per_second: 1000, burst_count: 1000}
rc_invites:
  per_room: {per_second: 1000, burst_count: 1000}
  per_user: {per_second: 1000, burst_count: 1000}
rc_delayed_event_mgmt: {per_second: 1000, burst_count: 1000}
YAML
    cat > "$WORK/log.yaml" <<YAML
version: 1
formatters:
  plain: {format: '%(asctime)s %(levelname)s %(name)s %(message)s'}
handlers:
  console: {class: logging.StreamHandler, formatter: plain}
root: {level: WARNING, handlers: [console]}
YAML
    cat > "$WORK/livekit.yaml" <<YAML
port: ${LK_PORT}
bind_addresses: ['127.0.0.1']
rtc:
  tcp_port: 7881
  port_range_start: 50100
  port_range_end: 50120
  use_external_ip: false
  node_ip: 127.0.0.1
keys:
  messenger-test: nur-ein-testwert-mit-mindestens-32-zeichen
room:
  auto_create: true
YAML
    chmod -R a+rX "$WORK"
    docker run -d --name "$SYNAPSE" --network host \
      -v "$WORK:/data:ro" \
      --entrypoint python3 "$SYNAPSE_IMAGE" \
      -m synapse.app.homeserver --config-path /data/homeserver.yaml >/dev/null
    docker run -d --name "$LIVEKIT" --network host \
      -v "$WORK/livekit.yaml:/livekit.yaml:ro" \
      "$LIVEKIT_IMAGE" --config /livekit.yaml >/dev/null
    CALLTEST_HOMESERVER="http://127.0.0.1:${HS_PORT}" \
      CALLTEST_LIVEKIT_URL="ws://127.0.0.1:${LK_PORT}" \
      CALLTEST_TOKEN_PORT="${TOKEN_PORT}" \
      nohup python3 "$HERE/calltest_token.py" >/dev/null 2>&1 &
    echo $! > "$WORK/token.pid"
    for _ in $(seq 1 60); do
      if curl -fsS --noproxy '*' "http://127.0.0.1:${HS_PORT}/_matrix/client/versions" >/dev/null 2>&1 \
        && curl -fsS --noproxy '*' "http://127.0.0.1:${LK_PORT}/" >/dev/null 2>&1; then
        echo "Synapse laeuft auf http://127.0.0.1:${HS_PORT}, LiveKit auf ws://127.0.0.1:${LK_PORT}"
        exit 0
      fi
      sleep 1
    done
    echo "Anruf-Testumgebung antwortet nicht" >&2
    docker logs --tail 30 "$SYNAPSE" >&2 || true
    docker logs --tail 30 "$LIVEKIT" >&2 || true
    exit 1
    ;;
  stop)
    if [ -f "$WORK/token.pid" ]; then
      kill "$(cat "$WORK/token.pid")" 2>/dev/null || true
      rm "$WORK/token.pid"
    fi
    docker stop "$SYNAPSE" "$LIVEKIT" >/dev/null
    docker rm "$SYNAPSE" "$LIVEKIT" >/dev/null
    echo "Anruf-Testumgebung gestoppt"
    ;;
  *)
    echo "Aufruf: $0 start|stop" >&2
    exit 2
    ;;
esac
