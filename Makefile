.PHONY: prereqs build test run-local run-cloud stop-dev clean

prereqs:
	@./scripts/install-prereqs.sh

build:
	@mkdir -p bin
	@go build -o bin/worker ./cmd/worker
	@go build -o bin/starter ./cmd/starter

test:
	@go test ./... -count=1

run-local:
	@./run-local.sh

run-cloud:
	@./run-cloud.sh

stop-dev:
	@./scripts/stop-dev-server.sh

clean:
	@rm -rf bin/ tmp/
