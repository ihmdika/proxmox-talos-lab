SHELL := bash
.SHELLFLAGS := -euo pipefail -c

.PHONY: host-up host-clean up down status lint

host-up:
	bash scripts/proxmox-host.sh up

host-clean:
	bash scripts/proxmox-host.sh clean

up:
	tofu -chdir=tofu init -upgrade
	tofu -chdir=tofu apply -auto-approve

down:
	tofu -chdir=tofu destroy -auto-approve

status:
	kubectl --kubeconfig out/kubeconfig get nodes -o wide

lint:
	bash -n scripts/proxmox-host.sh
	@if command -v shellcheck >/dev/null 2>&1; then shellcheck scripts/proxmox-host.sh; fi
	@if command -v tofu >/dev/null 2>&1; then tofu fmt -check -recursive tofu/; fi
