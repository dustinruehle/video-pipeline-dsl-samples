#!/usr/bin/env bash
# Run the walkthrough against a local Temporal dev server (started if needed).
#
# Flags:
#   --step | -s   Pause before each beat and wait for Enter.
# Env:
#   DEV_PORT      Dev server port (default 7233; the UI is DEV_PORT + 1000).
set -euo pipefail
export TEMPORAL_TARGET=dev
export DEV_PORT="${DEV_PORT:-7233}"
export DEV_UI_PORT="${DEV_UI_PORT:-$((DEV_PORT + 1000))}"
export TEMPORAL_ADDRESS="localhost:$DEV_PORT"
export TEMPORAL_NAMESPACE=default
export TEMPORAL_UI_URL="http://localhost:$DEV_UI_PORT"

case "${1:-}" in
    --step|-s) export DEMO_STEP=1 ;;
    "") ;;
    *) echo "unknown flag: $1 (use --step to pause before each beat)" >&2; exit 2 ;;
esac

./scripts/start-dev-server.sh
./scripts/register-search-attrs.sh
./scripts/ensure-sample-video.sh
exec ./scripts/walkthrough.sh
