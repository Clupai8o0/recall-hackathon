SHELL := /bin/bash
.DEFAULT_GOAL := help

SWIFT ?= swift

.PHONY: help daemon web dev install

help: ## Show this help.
	@awk 'BEGIN {FS = ":.*##"; printf "Recall Hackathon\n\n"} \
		/^[a-zA-Z_-]+:.*?##/ { printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

daemon: ## Run the headless Mac daemon.
	cd daemon && $(SWIFT) run RecallDaemon

web: ## Run the Next.js web UI.
	cd apps/web && npm run dev

dev: ## Run daemon + web together.
	@trap 'kill 0' SIGINT; \
	  cd daemon && $(SWIFT) run RecallDaemon & \
	  cd apps/web && npm run dev & \
	  wait

install: ## Install web dependencies.
	cd apps/web && npm install

build-daemon: ## Build release daemon binaries.
	cd daemon && $(SWIFT) build -c release

build-web: ## Build the Next.js app.
	cd apps/web && npm run build
