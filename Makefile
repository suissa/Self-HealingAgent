.PHONY: help setup build-go build-node run-supervised run-supervised-go run-supervised-node install-go install-node clean

help:
	@echo "Healme - Auto-Healing CLI Agent"
	@echo ""
	@echo "Build Commands:"
	@echo "  make build-go             - Build Go binary to dist/"
	@echo "  make build-node           - Build Node.js wrapper to dist/"
	@echo ""
	@echo "Run Commands:"
	@echo "  make run-supervised       - Run command with Healme: make run-supervised CMD='make dev'"
	@echo "  make run-supervised-go    - Run with Go supervisor:   make run-supervised-go CMD='make dev'"
	@echo "  make run-supervised-node  - Run with Node supervisor: make run-supervised-node CMD='npm run dev'"
	@echo ""
	@echo "Install Commands:"
	@echo "  make install-go           - Build Go binary and install globally"
	@echo "  make install-node         - Install Node.js CLI globally"
	@echo ""
	@echo "Other Commands:"
	@echo "  make setup                - Initial setup (install dependencies, make executable)"
	@echo "  make logs                 - Show latest log tail"
	@echo "  make logs-all             - List all log files"
	@echo "  make clean                - Clean logs and build artifacts"
	@echo ""

setup:
	@echo "Setting up Healme..."
	chmod +x healme.sh
	mkdir -p .supervisor-logs
	mkdir -p dist
	@echo "✓ Setup complete"

# ─── Build ───────────────────────────────────────────────────────────────────

build-go:
	@echo "Building Go binary..."
	@mkdir -p dist
	go build -ldflags="-s -w" -o dist/healme ./cmd/supervisor
	@echo "✓ Go binary built: dist/healme"

build-node:
	@echo "Building Node.js wrapper..."
	@mkdir -p dist
	@cp src/supervisor.mjs dist/healme.mjs 2>/dev/null || true
	@printf '#!/bin/sh\nexec node "%s/src/supervisor.mjs" "$$@"\n' "$(CURDIR)" > dist/healme
	@chmod +x dist/healme
	@echo "✓ Node.js wrapper built: dist/healme"

# ─── Run with Supervisor ─────────────────────────────────────────────────────

run-supervised:
	@if [ -z "$(CMD)" ]; then \
		echo "Usage: make run-supervised CMD='your command here'"; \
		echo "Example: make run-supervised CMD='make dev'"; \
		exit 1; \
	fi
	./healme.sh $(CMD)

# Run a command using the Go-compiled supervisor
run-supervised-go: build-go
	@if [ -z "$(CMD)" ]; then \
		echo "Usage: make run-supervised-go CMD='your command here'"; \
		echo "Example: make run-supervised-go CMD='make dev'"; \
		echo ""; \
		echo "Running demo: echo 'Hello from Healme (Go)'"; \
		./dist/healme echo "Hello from Healme Go"; \
	else \
		./dist/healme $(CMD); \
	fi

# Run a command using the Node.js supervisor
run-supervised-node:
	@if [ -z "$(CMD)" ]; then \
		echo "Usage: make run-supervised-node CMD='your command here'"; \
		echo "Example: make run-supervised-node CMD='npm run dev'"; \
		echo ""; \
		echo "Running demo: echo 'Hello from Healme Node.js'"; \
		node src/supervisor.mjs echo "Hello from Healme Node.js"; \
	else \
		node src/supervisor.mjs $(CMD); \
	fi

# Example: Run with Bash supervisor wrapping external project
run-supervised-bash:
	@echo "Running with Bash supervisor..."
	./healme.sh $(CMD)

# ─── Install Globally ───────────────────────────────────────────────────────

install-go:
	@echo "Installing Go version globally..."
	node scripts/install-global.mjs go

install-node:
	@echo "Installing Node.js version globally..."
	node scripts/install-global.mjs node

# ─── Logs ────────────────────────────────────────────────────────────────────

# Show logs from latest run
logs:
	@tail -100 $$(ls -t .supervisor-logs/* 2>/dev/null | head -1)

# Show all supervisor logs
logs-all:
	@ls -lh .supervisor-logs/ | tail -20

# ─── Clean ───────────────────────────────────────────────────────────────────

clean:
	@echo "Cleaning Healme logs and build artifacts..."
	rm -rf .supervisor-logs/*.log
	rm -rf dist/
	@echo "✓ Cleaned"

# Development: watch for error pattern changes
dev-watch:
	@echo "Watching error-patterns.conf..."
	@while true; do \
		inotifywait -e modify error-patterns.conf && \
		echo "Pattern file updated, validating..."; \
	done
