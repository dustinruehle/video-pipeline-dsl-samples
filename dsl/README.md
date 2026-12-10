# DSL plans

Each `*.yaml` file in this directory defines a derivative plan that the Workflow
can run. The schema:

```yaml
name: <string, required, unique identifier>
version: <int, required, bump on semantic change>
description: <string, optional>
derivatives:
  - kind: <one of types.DerivativeKind>
    depends_on: [<other kinds, optional>]
    config:                # optional map[string]any
      sleep_ms: 3000
```

Validation rules (enforced both client-side at submit time AND inside the
workflow as defense-in-depth):

1. `name` is required.
2. `version` is a positive integer.
3. `derivatives` is non-empty.
4. Every `kind` must be a known `DerivativeKind` (see `internal/types/types.go`).
5. Every `depends_on` entry must reference a `kind` present in the same file.
6. The dependency graph must be a DAG (no cycles).
7. Each `kind` appears at most once in a plan.

Each entry under `derivatives` is one step. A malformed plan never reaches the
Worker: the starter rejects it before calling `ExecuteWorkflow`.

To add a new plan, drop a new YAML file in this directory. No code change or
Worker restart is needed: the starter reads the file when you pass it with
`--plan-file`, and puts the whole plan in the Workflow's input. Runs already in
flight keep the plan they started with.

Steps added to a running Workflow with the `add_derivative` Signal run after
the plan finishes, so their `depends_on` can't name plan steps.
