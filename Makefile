TOFU ?= tofu
export TOFU

.DEFAULT_GOAL := help
.PHONY: help init plan apply ansible up status test failover destroy

help: ## Show targets
	@grep -E '^[a-z]+:.*##' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-10s %s\n", $$1, $$2}'

init: ## tofu init
	$(TOFU) -chdir=tofu init

plan: ## tofu plan
	$(TOFU) -chdir=tofu plan

apply: ## Create AWS resources and write ansible/inventory.ini
	$(TOFU) -chdir=tofu apply -auto-approve

ansible: ## Configure backends, proxies and keepalived
	cd ansible && ansible-playbook site.yml

up: init apply ## Everything: infra, wait for SSH, then Ansible
	@echo "Waiting 45s for the instances to boot..."; sleep 45
	$(MAKE) ansible
	$(MAKE) status

status: ## Who is MASTER, nginx/keepalived state
	./scripts/status.sh

test: ## Send requests to the VIP
	./scripts/test.sh

failover: ## Stop nginx on the MASTER and watch the VIP move
	./scripts/failover.sh

destroy: ## Delete everything
	$(TOFU) -chdir=tofu destroy -auto-approve
