package main

import (
	"context"
	"flag"
	"fmt"
	"log"
	"os"
	"time"

	"go.temporal.io/sdk/client"

	"github.com/dustinruehle/video-pipeline-dsl-samples/internal/mediaflow"
	"github.com/dustinruehle/video-pipeline-dsl-samples/internal/tclient"
	"github.com/dustinruehle/video-pipeline-dsl-samples/internal/types"
)

const taskQueue = "video-pipeline-dsl"

func main() {
	mediaID := flag.String("media-id", "", "MediaID (required)")
	planFile := flag.String("plan-file", "", "Path to a DSL YAML plan (required)")
	camera := flag.String("camera", "mobile", "camera model")
	source := flag.String("source", "mobile_app", "ingest source")
	input := flag.String("input", "samples/sample.mp4", "input video path")
	demoMode := flag.Bool("demo-mode", false, "pad activities for visible pause/resume")
	idPrefix := flag.String("id-prefix", envOr("DEMO_ID_PREFIX", "video-pipeline-dsl-"),
		"Workflow Id prefix; the Id is <prefix><media-id> (env DEMO_ID_PREFIX)")
	skipSA := flag.Bool("skip-search-attrs", os.Getenv("DEMO_SKIP_SEARCH_ATTRS") == "1",
		"do not upsert MediaID/CameraModel/MediaType; for Namespaces without them registered (env DEMO_SKIP_SEARCH_ATTRS=1)")
	flag.Parse()

	if *mediaID == "" || *planFile == "" {
		log.Fatalf("--media-id and --plan-file are required")
	}

	plan, err := mediaflow.ParseFile(*planFile)
	if err != nil {
		fmt.Fprintf(os.Stderr, "plan-file YAML is invalid: %v\n", err)
		os.Exit(1)
	}
	if err := plan.Validate(); err != nil {
		fmt.Fprintf(os.Stderr, "plan-file failed validation: %v\n", err)
		os.Exit(1)
	}

	c, err := tclient.New()
	if err != nil {
		log.Fatalf("tclient: %v", err)
	}
	defer c.Close()

	req := types.MediaIngestRequest{
		MediaID:     *mediaID,
		MediaType:   types.MediaType(plan.Name),
		CameraModel: types.CameraModel(*camera),
		Source:      types.Source(*source),
		InputPath:   *input,
		DemoMode:    *demoMode,
	}

	opts := client.StartWorkflowOptions{
		ID:                       *idPrefix + req.MediaID,
		TaskQueue:                taskQueue,
		WorkflowExecutionTimeout: 5 * time.Minute,
	}
	run, err := c.ExecuteWorkflow(context.Background(), opts, mediaflow.DynamicMediaWorkflow,
		mediaflow.MediaInput{Req: req, Plan: plan, SkipSearchAttributes: *skipSA})
	if err != nil {
		log.Fatalf("execute workflow: %v", err)
	}
	fmt.Printf("Started workflow %s (run %s)\n", run.GetID(), run.GetRunID())

	waitCtx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	runErr := run.Get(waitCtx, nil)

	desc, derr := c.DescribeWorkflowExecution(context.Background(), run.GetID(), run.GetRunID())
	status := "UNKNOWN"
	if derr == nil && desc.WorkflowExecutionInfo != nil && desc.WorkflowExecutionInfo.Status != 0 {
		status = desc.WorkflowExecutionInfo.Status.String()
	}
	fmt.Printf("Workflow %s ended with status %s\n", run.GetID(), status)
	fmt.Printf("View: %s/%s\n", tclient.UIBaseURL(), run.GetID())
	if runErr != nil {
		fmt.Printf("(workflow returned error: %v)\n", runErr)
	}
	os.Exit(0)
}

func envOr(key, def string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return def
}
