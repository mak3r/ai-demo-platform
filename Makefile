# ai-demo-platform: GPU-ready Kubernetes clusters for inference demos.
#   make help
# Config: config.env (defaults) < .env (yours, gitignored) < environment / make VAR=value
# e.g.  make up TARGET=laptop     make up GPU_INSTANCE_TYPE=g6.12xlarge

SHELL := /bin/bash
S := scripts

.DEFAULT_GOAL := help
.PHONY: help prereqs config up down laptop-uninstall start extend status kubeconfig ssh nuke \
        gpu-operator gpu-operator-status gpu-operator-uninstall lint fmt validate

help: ## Show targets
	@awk 'BEGIN{FS=":.*## "} /^[a-zA-Z0-9_-]+:.*## /{printf "  \033[36m%-24s\033[0m %s\n",$$1,$$2}' $(MAKEFILE_LIST)

prereqs: ## Check tools, credentials and access for TARGET
	@$(S)/check-prereqs.sh

config: ## Show effective config (secrets masked) and AWS identity
	@$(S)/config.sh

up: prereqs ## Create the cluster for TARGET (aws|laptop) and fetch kubeconfig
	@$(S)/up.sh

down: ## AWS: destroy the cluster. Laptop: stop k3s (keeps it installed)
	@$(S)/down.sh

laptop-uninstall: ## Laptop: uninstall k3s and delete all cluster data
	@LAPTOP_UNINSTALL=1 TARGET=laptop $(S)/laptop-down.sh

start: ## AWS: start instances stopped by the TTL and reset TTL
	@$(S)/start.sh

extend: ## AWS: push the poweroff time out, e.g. make extend HOURS=4
	@$(S)/extend.sh

status: ## AWS: list ai-demo instances, uptime, expiry, estimated cost
	@$(S)/status.sh

kubeconfig: ## (Re)fetch kubeconfig; prints the export line
	@$(S)/kubeconfig.sh

ssh: ## ssh to the server/laptop. Run a command: make ssh CMD="nvidia-smi"
	@$(S)/ssh.sh $(CMD)

nuke: ## AWS: delete EVERYTHING tagged Project=ai-demo in the region (asks first)
	@$(S)/nuke.sh

gpu-operator: ## Install the baseline NVIDIA GPU Operator on TARGET
	@$(S)/gpu-operator.sh install

gpu-operator-status: ## Show GPU Operator pods and GPU capacity
	@$(S)/gpu-operator.sh status

gpu-operator-uninstall: ## Remove the GPU Operator
	@$(S)/gpu-operator.sh uninstall

fmt: ## Format OpenTofu code
	@tofu fmt -recursive tofu

validate: ## Validate OpenTofu code (no AWS calls)
	@tofu -chdir=tofu/envs/aws init -backend=false -input=false >/dev/null && tofu -chdir=tofu/envs/aws validate

lint: validate ## shellcheck + tofu fmt check
	@tofu fmt -check -recursive tofu
	@if command -v shellcheck >/dev/null; then shellcheck -x lib/*.sh scripts/*.sh laptop/*.sh; else echo "shellcheck not installed; skipping"; fi
