package main

import (
	"log"

	"go.temporal.io/sdk/worker"

	"github.com/dustinruehle/video-pipeline-dsl-samples/internal/activities"
	"github.com/dustinruehle/video-pipeline-dsl-samples/internal/mediaflow"
	"github.com/dustinruehle/video-pipeline-dsl-samples/internal/searchattrs"
	"github.com/dustinruehle/video-pipeline-dsl-samples/internal/tclient"
)

const taskQueue = "video-pipeline-dsl"

func main() {
	c, err := tclient.New()
	if err != nil {
		log.Fatalf("tclient: %v", err)
	}
	defer c.Close()

	_ = searchattrs.EnsureRegistered(c)

	w := worker.New(c, taskQueue, worker.Options{})
	w.RegisterWorkflow(mediaflow.DynamicMediaWorkflow)
	w.RegisterActivity(activities.ProduceDerivative)

	log.Printf("worker started on task queue %s", taskQueue)
	if err := w.Run(worker.InterruptCh()); err != nil {
		log.Fatalf("worker run: %v", err)
	}
}
