# YAML-driven video pipeline on Temporal

This sample runs a video processing pipeline whose steps come from a YAML plan file. To add a device or media type that reuses existing steps, you write a new plan file. You don't change Workflow code or restart Workers.

It's written in Go and runs on a local Temporal dev server or on Temporal Cloud.

## What you need

- Go 1.24 or later
- The [Temporal CLI](https://docs.temporal.io/cli)
- `ffmpeg` and `ffprobe`

On macOS with Homebrew, `make prereqs` installs `ffmpeg` and the Temporal CLI and checks the rest.

## Run the walkthrough locally

```sh
./run-local.sh
```

The script starts a Temporal dev server if one isn't running, creates a 10-second test clip in `samples/`, starts one Worker and runs six beats. It takes about 2 minutes. Add `--step` to pause before each beat.

Open the Temporal UI at http://localhost:8233 to see each Workflow. To use other ports, set `DEV_PORT`; the UI port is `DEV_PORT` plus 1000:

```sh
DEV_PORT=7477 ./run-local.sh     # server on 7477, UI on http://localhost:8477
make stop-dev                    # stop the dev server when you're done
```

## Run the walkthrough on Temporal Cloud

1. Copy `.env.cloud.example` to `.env.cloud` and fill in your Namespace address, Namespace and API key. `.env.cloud` is ignored by git.
2. Choose how to handle Search Attributes. The Workflow tags each run with `MediaID`, `CameraModel` and `MediaType`.
   - To search by them, add the three as Keyword Search Attributes to your Namespace in the Cloud UI, or run `tcld login` and let `run-cloud.sh` add them with `tcld` (`DEMO_SKIP_SEARCH_ATTRS=0`).
   - Otherwise set `DEMO_SKIP_SEARCH_ATTRS=1`. Runs skip the tags, and you find them by Workflow Id.
3. Run it:

   ```sh
   ./run-cloud.sh
   ```

The script refuses a Namespace name that looks like production. Use a test Namespace.

## What the walkthrough shows

| Beat | Plan | Activities | What it shows |
|---|---|---|---|
| 1 | `dsl/short_clip.yaml` | 4 | A plan from YAML |
| 2 | `dsl/spherical_chaptered.yaml` | 12 | A bigger plan on the same Workflow code; steps run in parallel where their dependencies allow |
| 3 | `dsl/new_camera_model.yaml` | 9 | A new camera model added as a plan file, with no code change and no Worker restart |
| 4 | `dsl/demo/short_with_thumb.yaml` | 5 | Adding a step to a plan |
| 5 | `dsl/spherical_chaptered.yaml` plus a Signal | 13 | Adding a step to a running Workflow with the `add_derivative` Signal |
| 6 | `dsl/demo/bad_cycle.yaml` | 0 | A plan with a dependency cycle is rejected before any Workflow starts |

## Add a device

1. Write a plan in `dsl/`. Each step names a `kind` and the steps it depends on:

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

2. Run `./run-local.sh` once first: it starts the dev server and registers the Search Attributes the Workflow sets. Then start a Worker and start a Workflow with the new plan:

   ```sh
   make build
   ./bin/worker &
   ./bin/starter --media-id cam-001 --camera action_pro \
       --plan-file dsl/my_new_camera.yaml --input samples/sample.mp4
   ```

   The binaries connect to `localhost:7233` by default. If you set `DEV_PORT`, export `TEMPORAL_ADDRESS=localhost:$DEV_PORT` and `TEMPORAL_UI_URL=http://localhost:$((DEV_PORT + 1000))` first. For Temporal Cloud, load `.env.cloud` with `set -a; . ./.env.cloud; set +a`.

The starter checks the plan before it starts anything: every `kind` must be known, every `depends_on` entry must name a step in the same plan, and the steps can't form a cycle. `dsl/README.md` has the full rules.

The known step kinds are in `internal/types/types.go`: `metadata`, `custom_encode`, `ffmpeg_encode`, `hls`, `edit_proxy`, `stabilize`, `concat`, `preview`, `thumbnail`, `projection`, `bitrate_low`, `bitrate_high` and `publish`.

## Add a step kind

A new kind of step needs code, so it needs a Worker deploy:

1. Add the kind to `DerivativeKind` and `KnownDerivativeKinds` in `internal/types/types.go`.
2. Handle it in the `switch` in `internal/activities/produce.go`.
3. Run `make test`, then deploy the new Worker.

Workflows already running keep the plan they started with, because the plan is part of each Workflow's input.

## How it works

- `cmd/starter` reads and checks the YAML plan, then starts `DynamicMediaWorkflow` with the plan in its input. The Workflow Id is the prefix plus `--media-id`.
- The Workflow (`internal/mediaflow`) checks the plan again, then runs each step as an Activity in dependency order (`internal/planexec`). Steps run in levels: the steps in a level run in parallel, and the next level starts when they all finish.
- After the plan finishes, the Workflow runs any steps it received through the `add_derivative` Signal.
- `cmd/worker` runs the Workflow and one Activity, `ProduceDerivative`, which picks the work by step kind. Long steps send Heartbeats.

## Tests

```sh
make test
```

The tests cover plan parsing and checks, the Workflow with mocked Activities, the Activities with small test clips, and a replay of a captured 12-step history to catch changes that would break running Workflows.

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

Parts of `internal/activities/subroutines.go` are adapted from [temporal-community/temporal-ffmpeg-pipeline](https://github.com/temporal-community/temporal-ffmpeg-pipeline) (MIT). See `NOTICES.md`.
