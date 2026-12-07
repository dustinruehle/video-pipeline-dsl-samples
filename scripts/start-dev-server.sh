#!/usr/bin/env bash
# Idempotent start of the Temporal dev server. Safe to call repeatedly.
# Ports: DEV_PORT (default 7233) for the frontend, DEV_UI_PORT (default
# DEV_PORT + 1000) for the Web UI.
set -euo pipefail

DEV_PORT="${DEV_PORT:-7233}"
DEV_UI_PORT="${DEV_UI_PORT:-$((DEV_PORT + 1000))}"
export TEMPORAL_ADDRESS="localhost:$DEV_PORT"
mkdir -p tmp

if temporal operator namespace describe default >/dev/null 2>&1; then
    echo "Dev server already up on $TEMPORAL_ADDRESS."
    exit 0
fi

echo "Starting Temporal dev server on $TEMPORAL_ADDRESS, UI on http://localhost:$DEV_UI_PORT (logs: tmp/dev-server.log)..."
nohup temporal server start-dev --port "$DEV_PORT" --ui-port "$DEV_UI_PORT" \
    --db-filename ./tmp/temporal.db --log-level error >tmp/dev-server.log 2>&1 &
echo $! > tmp/dev-server.pid

i=0
while [ $i -lt 60 ]; do
    if temporal operator namespace describe default >/dev/null 2>&1; then
        echo "Dev server is up (pid $(cat tmp/dev-server.pid))."
        exit 0
    fi
    sleep 0.5
    i=$((i + 1))
done

echo "ERROR: dev server failed to come up within 30 seconds. See tmp/dev-server.log" >&2
exit 1
