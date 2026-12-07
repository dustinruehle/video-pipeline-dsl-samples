package mediaflow

import (
	"go.temporal.io/sdk/temporal"
	"go.temporal.io/sdk/workflow"

	"github.com/dustinruehle/video-pipeline-dsl-samples/internal/planexec"
	"github.com/dustinruehle/video-pipeline-dsl-samples/internal/searchattrs"
	"github.com/dustinruehle/video-pipeline-dsl-samples/internal/types"
)

// MediaInput is what enters workflow history. The Plan struct has already
// been parsed and validated by the starter: but we re-validate inside the
// workflow as defense-in-depth so tests that bypass the starter still see a
// clean InvalidPlan failure on bad input.
type MediaInput struct {
	Req  types.MediaIngestRequest
	Plan Plan
	// SkipSearchAttributes turns off the MediaID/CameraModel/MediaType upsert
	// for this run. Use it on a Namespace where those custom Search Attributes
	// are not registered (the upsert would fail the Workflow Task). It is part
	// of the input, so the choice is fixed per run and replay-safe. Default
	// false keeps the original behavior and the captured histories unchanged.
	SkipSearchAttributes bool `json:",omitempty"`
}

// DynamicMediaWorkflow runs the plan it receives in its input. The plan comes
// from a YAML file, so a new plan needs no Workflow code change.
//
// In addition to the YAML-driven main plan, the workflow drains a signal
// channel named SignalAddDerivative after the main plan completes. Any steps
// received via that signal are executed through the same planexec.Execute -
// proving runtime mutability of a running workflow (complement to the
// design-time flexibility of editing the YAML file).
func DynamicMediaWorkflow(ctx workflow.Context, in MediaInput) error {
	if !in.SkipSearchAttributes {
		if err := searchattrs.UpsertForWorkflow(ctx, in.Req); err != nil {
			return err
		}
	}
	if err := in.Plan.Validate(); err != nil {
		return temporal.NewNonRetryableApplicationError(
			"plan validation failed", "InvalidPlan", err)
	}
	if _, err := planexec.Execute(ctx, in.Plan.ToSteps(), in.Req); err != nil {
		return err
	}

	ch := workflow.GetSignalChannel(ctx, types.SignalAddDerivative)
	var extras []types.DerivativeStep
	for {
		var s types.DerivativeStep
		if !ch.ReceiveAsync(&s) {
			break
		}
		extras = append(extras, s)
	}
	if len(extras) > 0 {
		if _, err := planexec.Execute(ctx, extras, in.Req); err != nil {
			return err
		}
	}
	return nil
}
