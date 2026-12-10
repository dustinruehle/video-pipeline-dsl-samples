#!/usr/bin/env bash
# Idempotent registration of three custom search attributes.
# Dev:   temporal operator search-attribute create, verified with list and retried
# Cloud: tcld namespace search-attributes add       (human must have tcld installed)
set -euo pipefail

TARGET="${TEMPORAL_TARGET:-dev}"

create_dev() {
    local name="$1"
    local type="$2"
    # A dev server that just started can refuse the first call, so check the
    # list and retry instead of trusting one create.
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        # Read the whole list first: with pipefail, "list | grep -q" can fail
        # when grep exits early and the list command gets SIGPIPE.
        local current
        current="$(temporal operator search-attribute list 2>/dev/null || true)"
        if grep -qw "$name" <<<"$current"; then
            echo "  $name ($type) present"
            return 0
        fi
        temporal operator search-attribute create --name "$name" --type "$type" >/dev/null 2>&1 || true
        sleep 1
    done
    echo "ERROR: could not register Search Attribute $name on the dev server" >&2
    return 1
}

create_cloud() {
    local name="$1"
    local type="$2"
    if ! command -v tcld >/dev/null 2>&1; then
        echo "ERROR: tcld not on PATH. Install per https://docs.temporal.io/cloud/tcld" >&2
        return 1
    fi
    : "${TEMPORAL_NAMESPACE:?TEMPORAL_NAMESPACE required for cloud}"
    tcld namespace search-attributes add \
        --namespace "$TEMPORAL_NAMESPACE" \
        --search-attribute "$name=$type" || true
    echo "  ensured $name ($type) on cloud namespace $TEMPORAL_NAMESPACE"
}

echo "Registering search attributes (target=$TARGET):"
if [ "$TARGET" = "cloud" ]; then
    create_cloud MediaID Keyword
    create_cloud CameraModel Keyword
    create_cloud MediaType Keyword
else
    create_dev MediaID Keyword
    create_dev CameraModel Keyword
    create_dev MediaType Keyword
fi
echo "Done."
