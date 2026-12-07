#!/usr/bin/env bash
# Six-beat walkthrough of YAML-driven Workflows. Called by ./run-local.sh and
# ./run-cloud.sh. Starts one Worker, runs each beat, stops the Worker.
set -euo pipefail
source scripts/lib.sh
mkdir -p tmp bin

WF_PREFIX="${DEMO_ID_PREFIX:-video-pipeline-dsl-}"
export DEMO_ID_PREFIX="$WF_PREFIX"

say "=== YAML-driven video pipeline on TEMPORAL_TARGET=${TEMPORAL_TARGET:-dev} ==="
say "UI: $(ui_url)"
echo

go build -o bin/worker ./cmd/worker
go build -o bin/starter ./cmd/starter

./bin/worker >tmp/worker.log 2>&1 &
echo $! > tmp/worker.pid
wait_for_worker "$(cat tmp/worker.pid)" tmp/worker.log || die "Worker failed to start (see tmp/worker.log)"

cleanup() {
    [ -f tmp/worker.pid ] && kill "$(cat tmp/worker.pid)" 2>/dev/null || true
    rm -f tmp/worker.pid
}
trap cleanup EXIT

run_plan() {
    # run_plan <media-id prefix> <camera> <plan file>
    local mid
    mid=$(new_media_id "$1")
    ./bin/starter --media-id "$mid" --camera "$2" --plan-file "$3" \
        --input samples/sample.mp4 --demo-mode
    LAST_ID="${WF_PREFIX}$mid"
}

pause_step "[1/6] A four-step plan from YAML."
say "[1/6] Four-step plan: dsl/short_clip.yaml"
cat dsl/short_clip.yaml
run_plan short mobile dsl/short_clip.yaml; ID_1=$LAST_ID
say "    4 Activities from a YAML plan."
echo

pause_step "[2/6] A twelve-step plan, same Workflow code."
say "[2/6] Twelve-step plan: dsl/spherical_chaptered.yaml"
cat dsl/spherical_chaptered.yaml
run_plan spherical spherical dsl/spherical_chaptered.yaml; ID_2=$LAST_ID
say "    12 Activities. Steps run in parallel where the dependencies allow."
echo

pause_step "[3/6] A new camera model: a new YAML plan, no code change, no Worker restart."
say "[3/6] New camera model: dsl/new_camera_model.yaml"
cat dsl/new_camera_model.yaml
run_plan newcam action_pro dsl/new_camera_model.yaml; ID_3=$LAST_ID
say "    9 Activities. The Worker kept running; only the plan file is new."
echo

pause_step "[4/6] Add a step to an existing plan: dsl/demo/short_with_thumb.yaml adds a thumbnail."
say "[4/6] Add a step: diff of the two plans"
diff dsl/short_clip.yaml dsl/demo/short_with_thumb.yaml || true
run_plan thumb mobile dsl/demo/short_with_thumb.yaml; ID_4=$LAST_ID
say "    5 Activities. Still no code change and no Worker restart."
echo

pause_step "[5/6] Add a step to a running Workflow with a Signal."
say "[5/6] Signal a running Workflow to add a thumbnail"
MID_SIG=$(new_media_id signal)
ID_5="${WF_PREFIX}$MID_SIG"
./bin/starter --media-id "$MID_SIG" --camera spherical \
    --plan-file dsl/spherical_chaptered.yaml --input samples/sample.mp4 --demo-mode &
STARTER_PID=$!
sleep 3
say "    temporal workflow signal --workflow-id $ID_5 --name add_derivative"
temporal workflow signal \
    --workflow-id "$ID_5" \
    --name add_derivative \
    --input '{"Kind":"thumbnail","DependsOn":[]}' >tmp/signal.log 2>&1 \
    || say "    (Signal failed, see tmp/signal.log)"
wait "$STARTER_PID" || true
say "    13 Activities: the 12-step plan, then the step the Signal added. One Workflow Id, one history."
echo

pause_step "[6/6] A plan with a cycle is rejected before it starts."
say "[6/6] Bad plan: dsl/demo/bad_cycle.yaml"
cat dsl/demo/bad_cycle.yaml
run_plan bad mobile dsl/demo/bad_cycle.yaml || true
say "    Rejected at submit. No Workflow started."
echo

say "=== Done. Workflow Ids ($(ui_url)) ==="
say "    $ID_1   (4 steps)"
say "    $ID_2   (12 steps)"
say "    $ID_3   (9 steps, new camera model)"
say "    $ID_4   (5 steps, step added in YAML)"
say "    $ID_5   (13 steps, step added by Signal)"
