# YAML-driven video pipeline on Temporal

This sample runs a video processing pipeline whose steps come from a YAML plan file. To support a new device or media type that reuses existing steps, you write a new plan file. You don't change Workflow code or redeploy Workers.

It's written in Go with the [Temporal Go SDK](https://docs.temporal.io/develop/go). The starter and the Worker run on your machine and connect to a local Temporal dev server or to [Temporal Cloud](https://docs.temporal.io/cloud).

**In this README**

- [How it works](#how-it-works)
- [What you need](#what-you-need)
- [Run the walkthrough locally](#run-the-walkthrough-locally) or [on Temporal Cloud](#run-the-walkthrough-on-temporal-cloud)
- [Tutorial: add a new device](#tutorial-add-a-new-device)
- [Add a new kind of step](#add-a-new-kind-of-step)
- [Tests](#tests), [Layout](#layout), [Clean up](#clean-up)

## How it works

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/how-it-works-dark.svg">
  <img src="docs/how-it-works-light.svg" alt="Your code on the left: a plan file read by the starter, and a Worker that runs the Workflow and its Activity. Temporal Service on the right: the Task Queue and one Event History per run. The starter starts a Workflow with the plan as input; the Worker polls the Task Queue for tasks and returns results; Temporal records each result in the Event History." width="800">
</picture>

1. The **starter** reads a plan file, checks it, and starts one [Workflow](https://docs.temporal.io/workflows) run per media item. The whole plan goes into the Workflow's input, so each run keeps the plan it started with.
2. The **Worker** runs the Workflow, `DynamicMediaWorkflow`. It checks the plan again, then runs each step as an [Activity](https://docs.temporal.io/activities) in dependency order. Steps in the same level run in parallel.
3. One Activity, `ProduceDerivative`, does the work. It looks at the step's `kind` and runs that work. It has no list of devices or plans; it only knows how to do each kind of step.
4. Temporal records every step, retry and failure in the run's [Event History](https://docs.temporal.io/workflow-execution/event). If a Worker stops in the middle of a run, another Worker picks up from the last finished step.

The split is simple: new combinations and orders of existing steps are config, and new kinds of steps are code.

### Temporal features in this sample

| Feature | Where you see it |
|---|---|
| [Workflow Id](https://docs.temporal.io/workflow-execution/workflowid-runid) | One run per media item: the Id is a prefix plus `--media-id` |
| [Task Queue](https://docs.temporal.io/task-queue) | The starter and the Worker meet on `video-pipeline-dsl` |
| [Retry Policy](https://docs.temporal.io/encyclopedia/retry-policies) | Every step: 5 attempts, backoff from 1 to 10 seconds |
| [Heartbeats](https://docs.temporal.io/encyclopedia/detecting-activity-failures) | Long steps report progress; a stopped Worker is detected in 10 seconds |
| [Signals](https://docs.temporal.io/develop/go/message-passing#signals) | `add_derivative` adds a step to one running Workflow |
| [Search Attributes](https://docs.temporal.io/search-attribute) | Each run is tagged with `MediaID`, `CameraModel` and `MediaType` |
| [Replay testing](https://docs.temporal.io/develop/go/testing-suite#replay) | `make test` replays a captured history against the current code |

For a smaller, general example of the same idea, see the [Go SDK DSL sample](https://github.com/temporalio/samples-go/tree/main/dsl).

## What you need

- Go 1.24 or later
- The [Temporal CLI](https://docs.temporal.io/cli/setup-cli)
- `ffmpeg` and `ffprobe`

On macOS with Homebrew, `make prereqs` installs `ffmpeg` and the Temporal CLI and checks the rest.

```sh
git clone https://github.com/dustinruehle/video-pipeline-dsl-samples.git
cd video-pipeline-dsl-samples
make prereqs
make test
```

## Run the walkthrough locally

```sh
./run-local.sh
```

The script starts a [Temporal dev server](https://docs.temporal.io/cli/server#start-dev) if one isn't running, creates a 10-second test clip in `samples/`, starts one Worker and runs six beats. It takes about 2 minutes. Add `--step` to pause before each beat.

Open the Temporal UI at http://localhost:8233 to see each Workflow. To use other ports, set `DEV_PORT`; the UI port is `DEV_PORT` plus 1000:

```sh
DEV_PORT=7477 ./run-local.sh     # server on 7477, UI on http://localhost:8477
```

The dev server keeps running after the walkthrough, so you can use it for the [tutorial](#tutorial-add-a-new-device).

### What the walkthrough shows

| Beat | Plan | Steps | What it shows |
|---|---|---|---|
| 1 | `dsl/short_clip.yaml` | 4 | A plan from YAML |
| 2 | `dsl/spherical_chaptered.yaml` | 12 | A bigger plan on the same Workflow code; steps run in parallel where their dependencies allow |
| 3 | `dsl/new_camera_model.yaml` | 9 | A new camera model added as a plan file, with no code change and no Worker restart |
| 4 | `dsl/demo/short_with_thumb.yaml` | 5 | Adding a step to a plan |
| 5 | `dsl/spherical_chaptered.yaml` plus a Signal | 13 | Adding a step to a running Workflow with the `add_derivative` Signal |
| 6 | `dsl/demo/bad_cycle.yaml` | 0 | A plan with a dependency cycle is rejected before any Workflow starts |

Beat 6 ends with this error, which is expected:

```text
plan-file failed validation: dependency cycle: [metadata publish] -> metadata
```

## Run the walkthrough on Temporal Cloud

1. Copy `.env.cloud.example` to `.env.cloud` and fill in your Namespace address, Namespace and [API key](https://docs.temporal.io/cloud/api-keys). `.env.cloud` is ignored by git.
2. Choose how to handle Search Attributes. The Workflow tags each run with `MediaID`, `CameraModel` and `MediaType`.
   - To search by them, add the three as Keyword Search Attributes to your Namespace in the Cloud UI, or run [`tcld login`](https://docs.temporal.io/cloud/tcld) and let `run-cloud.sh` add them (`DEMO_SKIP_SEARCH_ATTRS=0`).
   - Otherwise set `DEMO_SKIP_SEARCH_ATTRS=1`. Runs skip the tags, and you find them by Workflow Id.
3. Run it:

   ```sh
   ./run-cloud.sh
   ```

The script refuses a Namespace name that looks like production. Use a test Namespace.

## Tutorial: add a new device

This tutorial adds a camera with its own plan, runs it, changes the plan while a video is in flight, adds a step to one running video, and stops the Worker in the middle of a run. Run `./run-local.sh` once first: it starts the dev server and registers the Search Attributes the Workflow sets.

The commands use two terminals. If you set `DEV_PORT`, run this in both first:

```sh
export TEMPORAL_ADDRESS=localhost:$DEV_PORT TEMPORAL_UI_URL=http://localhost:$((DEV_PORT + 1000))
```

For Temporal Cloud, run `set -a; . ./.env.cloud; set +a` in both terminals instead. The binaries and the `temporal` CLI read the same variables.

### 1. Start a Worker

**Terminal 1:**

```sh
make build
./bin/worker
```

You should see:

```text
worker started on task queue video-pipeline-dsl
```

Leave it running. The Worker registers one Workflow and one Activity. It doesn't need to know about the plan you're about to write.

### 2. Write a plan

Create `dsl/my_new_camera.yaml`. Each entry under `derivatives` is one step: a `kind` and the steps it depends on.

```yaml
name: my_new_camera
version: 1
description: Stabilized footage, HLS and a thumbnail.
derivatives:
  - kind: metadata
    depends_on: []
  - kind: stabilize
    depends_on: [metadata]
  - kind: hls
    depends_on: [stabilize]
  - kind: thumbnail
    depends_on: [stabilize]
  - kind: publish
    depends_on: [metadata, hls, thumbnail]
```

The Workflow runs it in four levels. `hls` and `thumbnail` run in parallel:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/plan-graph-dark.svg">
  <img src="docs/plan-graph-light.svg" alt="Plan my_new_camera in four levels: metadata, then stabilize, then hls and thumbnail in parallel, then publish, which also waits for metadata." width="700">
</picture>

The known step kinds are `metadata`, `custom_encode`, `ffmpeg_encode`, `hls`, `edit_proxy`, `stabilize`, `concat`, `preview`, `thumbnail`, `projection`, `bitrate_low`, `bitrate_high` and `publish` (`internal/types/types.go`). [`dsl/README.md`](dsl/README.md) has the full plan rules.

<details>
<summary>Optional: see what happens with a bad plan</summary>

The starter checks the plan before it starts anything. Each of these fails in under a second, and no Workflow starts.

| Mistake | Error |
|---|---|
| A typo in a `kind` | `plan-file failed validation: unknown derivative kind: "thumbnial"` |
| A `depends_on` that names a missing step | `plan-file failed validation: derivative "hls" depends on missing kind "stablize"` |
| A dependency cycle | `plan-file failed validation: dependency cycle: [metadata publish] -> metadata` |

To try the first one in terminal 2:

```sh
mkdir -p tmp
sed 's/kind: thumbnail/kind: thumbnial/' dsl/my_new_camera.yaml > tmp/typo.yaml
./bin/starter --media-id cam-002 --camera my_new_camera \
  --plan-file tmp/typo.yaml --input samples/sample.mp4
```

</details>

### 3. Run the new plan

**Terminal 2:**

```sh
./bin/starter --media-id cam-001 --camera my_new_camera \
  --plan-file dsl/my_new_camera.yaml --input samples/sample.mp4
```

You should see:

```text
Started workflow video-pipeline-dsl-cam-001 (run ...)
Workflow video-pipeline-dsl-cam-001 ended with status Completed
View: http://localhost:8233/namespaces/default/workflows/video-pipeline-dsl-cam-001
```

The Worker ran a plan it had never seen, with no restart. Open the View link: on the run's Timeline tab, each Activity is labeled with its step name. Find every run for this camera by Search Attribute:

```sh
temporal workflow list --query "CameraModel='my_new_camera'"
```

```text
   Status            WorkflowId                  Type
  Completed  video-pipeline-dsl-cam-001  DynamicMediaWorkflow
```

The output files are in `tmp/output/cam-001`.

### 4. Change the plan while a video is in flight

`--demo-mode` adds about 2 seconds to each step, so the first run is still going when you change the file. In terminal 2, start a video on version 1 in the background:

```sh
./bin/starter --media-id cam-003 --camera my_new_camera --demo-mode \
  --plan-file dsl/my_new_camera.yaml --input samples/sample.mp4 &
sleep 2
```

Edit `dsl/my_new_camera.yaml`: set `version: 2`, then replace the `publish` step with these four steps:

```yaml
  - kind: edit_proxy
    depends_on: [stabilize]
  - kind: bitrate_low
    depends_on: [hls]
  - kind: bitrate_high
    depends_on: [hls]
  - kind: publish
    depends_on: [metadata, hls, thumbnail, edit_proxy, bitrate_low, bitrate_high]
```

Start a second video on version 2 and wait for both:

```sh
./bin/starter --media-id cam-004 --camera my_new_camera --demo-mode \
  --plan-file dsl/my_new_camera.yaml --input samples/sample.mp4
wait
```

In the UI, `cam-003` ran 5 steps and `cam-004` ran 8. The first run started with version 1 in its input, so the edit didn't change it. Rolling a plan out or back is a file change, and a change never splits one video across two plans.

### 5. Add a step to one running video

A [Signal](https://docs.temporal.io/develop/go/message-passing#signals) sends a message to one running Workflow. Start a run, then send it an `add_derivative` Signal within a few seconds:

```sh
./bin/starter --media-id cam-005 --camera my_new_camera --demo-mode \
  --plan-file dsl/my_new_camera.yaml --input samples/sample.mp4 &
sleep 3
temporal workflow signal --workflow-id video-pipeline-dsl-cam-005 \
  --name add_derivative --input '{"Kind":"preview","DependsOn":[]}'
wait
```

```text
Signal workflow succeeded
Workflow video-pipeline-dsl-cam-005 ended with status Completed
```

The run has 9 steps: the plan's 8, then `preview`. Every other video still gets the plan as written. In this sample, Signal-added steps run after the plan finishes, so they can't depend on plan steps. On Temporal Cloud, the Workflow Id starts with your `DEMO_ID_PREFIX`.

### 6. Stop the Worker in the middle of a run

Start a run in terminal 2:

```sh
./bin/starter --media-id cam-006 --camera my_new_camera --demo-mode \
  --plan-file dsl/my_new_camera.yaml --input samples/sample.mp4 &
```

About 5 seconds later, stop the Worker in terminal 1 with Ctrl-C. Wait 10 seconds, then look at the run:

```sh
temporal workflow describe --workflow-id video-pipeline-dsl-cam-006
```

```text
Pending Activities: 1
  Type                  ProduceDerivative
  State                 Scheduled
  Attempt               2
  MaximumAttempts       5
```

The running step stopped sending [Heartbeats](https://docs.temporal.io/encyclopedia/detecting-activity-failures), so Temporal failed that attempt and scheduled a retry. Start the Worker again with `./bin/worker`. The run finishes from where it stopped; steps that already finished don't run again.

The starter stops waiting after 90 seconds, but the run keeps going. Each run has a 5-minute [Workflow Execution Timeout](https://docs.temporal.io/encyclopedia/detecting-workflow-failures), so restart the Worker within a few minutes.

## Add a new kind of step

Plans can only use known kinds. New kinds of work need code and a Worker deploy:

1. Add the kind to `DerivativeKind` and `KnownDerivativeKinds` in `internal/types/types.go`.
2. Handle it in the `switch` in `internal/activities/produce.go`.
3. Run `make test`.
4. Deploy the new Worker first, then rebuild the starter and ship the plans that use the new kind.

The starter and the Worker each check kinds against the list they were built with. An old starter rejects the new kind with `unknown derivative kind`, and a run that reaches an old Worker fails.

Adding a kind doesn't change how the Workflow orders steps, so runs already in flight replay as before. If you change the Workflow code itself, follow the [deterministic constraints](https://docs.temporal.io/workflow-definition#deterministic-constraints) and use [Worker Versioning](https://docs.temporal.io/production-deployment/worker-deployments/worker-versioning) so running Workflows finish on the code they started with.

## Tests

```sh
make test
```

The tests cover plan parsing and checks, the Workflow with mocked Activities, the Activities with small test clips, and a [replay test](https://docs.temporal.io/develop/go/testing-suite#replay). It runs a captured 12-step history through the current code and fails if a change would break running Workflows. Add histories from your own plans to cover more.

## Layout

| Path | What's in it |
|---|---|
| `cmd/worker`, `cmd/starter` | The Worker and the starter |
| `internal/mediaflow` | The Workflow and the plan parser |
| `internal/planexec` | Runs a plan's steps in dependency order |
| `internal/activities` | The Activity and the `ffmpeg` steps |
| `internal/types` | Shared types and the list of step kinds |
| `internal/tclient` | Connects to the dev server or to Temporal Cloud |
| `dsl/` | Plan files; `dsl/demo/` has the plans beats 4 and 6 use |
| `scripts/` | The walkthrough and helper scripts |
| `testdata/` | Test clips and the captured history |

## Clean up

Stop the Worker with Ctrl-C, then stop the dev server:

```sh
make stop-dev
```

Delete `tmp/` to remove the dev server's data and the output files.

## License

MIT. Parts of `internal/activities/subroutines.go` are adapted from [temporal-community/temporal-ffmpeg-pipeline](https://github.com/temporal-community/temporal-ffmpeg-pipeline) (MIT). See `NOTICES.md`.
