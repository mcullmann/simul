#!/usr/bin/env bash
# Wegwerf-Testserver (Conduit) fuer automatische Tests.
# Nur an 127.0.0.1 gebunden, ohne Federation, Daten nur im Arbeitsspeicher.
# Aufruf: scripts/testserver.sh start|stop
set -euo pipefail

NAME="${MESSENGER_TESTSERVER_NAME:-messenger-testserver}"
PORT="${MESSENGER_TESTSERVER_PORT:-6167}"
IMAGE="${MESSENGER_TESTSERVER_IMAGE:-matrixconduit/matrix-conduit:v0.10.18}"

case "${1:-}" in
  start)
    docker run -d --name "$NAME" \
      -p "127.0.0.1:${PORT}:6167" \
      --tmpfs /tmp/conduit-db \
      -e CONDUIT_CONFIG='' \
      -e CONDUIT_SERVER_NAME=matrix.test \
      -e CONDUIT_DATABASE_BACKEND=rocksdb \
      -e CONDUIT_DATABASE_PATH=/tmp/conduit-db \
      -e CONDUIT_ADDRESS=0.0.0.0 \
      -e CONDUIT_PORT=6167 \
      -e CONDUIT_ALLOW_REGISTRATION=true \
      -e CONDUIT_ALLOW_FEDERATION=false \
      "$IMAGE" >/dev/null
    for _ in $(seq 1 30); do
      if curl -fsS --noproxy '*' "http://127.0.0.1:${PORT}/_matrix/client/versions" >/dev/null 2>&1; then
        echo "Testserver laeuft auf http://127.0.0.1:${PORT}"
        exit 0
      fi
      sleep 1
    done
    echo "Testserver antwortet nicht" >&2
    docker logs "$NAME" >&2 || true
    exit 1
    ;;
  stop)
    docker stop "$NAME" >/dev/null
    docker rm "$NAME" >/dev/null
    echo "Testserver gestoppt"
    ;;
  *)
    echo "Aufruf: $0 start|stop" >&2
    exit 2
    ;;
esac
