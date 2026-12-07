#!/usr/bin/env bash
# Run the walkthrough against Temporal Cloud. Requires a filled-in .env.cloud
# (copy .env.cloud.example).
#
# Flags:
#   --step | -s   Pause before each beat and wait for Enter.
set -euo pipefail

[ -f .env.cloud ] || { echo "ERROR: .env.cloud not found. Copy .env.cloud.example and fill in your values."; exit 1; }
set -a; . ./.env.cloud; set +a

: "${TEMPORAL_ADDRESS:?required in .env.cloud}"
: "${TEMPORAL_NAMESPACE:?required in .env.cloud}"
: "${TEMPORAL_API_KEY:?required in .env.cloud}"
export TEMPORAL_TARGET=cloud

case "${1:-}" in
    --step|-s) export DEMO_STEP=1 ;;
    "") ;;
    *) echo "unknown flag: $1 (use --step to pause before each beat)" >&2; exit 2 ;;
esac

case "$TEMPORAL_NAMESPACE" in
    *prod*|*production*|*prd*|*live*)
        echo "ERROR: TEMPORAL_NAMESPACE='$TEMPORAL_NAMESPACE' looks like production. Use a test Namespace." >&2
        exit 1 ;;
esac

echo "Namespace: $TEMPORAL_NAMESPACE"
if [ "${DEMO_SKIP_SEARCH_ATTRS:-0}" = "1" ]; then
    echo "DEMO_SKIP_SEARCH_ATTRS=1: Workflows skip the Search Attribute upsert; find runs by Workflow Id."
else
    ./scripts/register-search-attrs.sh
fi
./scripts/ensure-sample-video.sh
exec ./scripts/walkthrough.sh
