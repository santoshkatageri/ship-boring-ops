# Clusters. Local dev is kind (Terraform only). EC2 targets are Terraform for the
# machines + Ansible for k3s, hardening and patching.
#
# Local dev (kind in OrbStack's Docker):
#   make up                    # 1 control plane + 1 worker; WORKERS=2 to change
#   make status | stop | start | down
#   make repair                # cluster deleted outside Terraform: recreate it
#   make argocd                # (re)install Argo CD + Image Updater, apply root app (run by `make up`)
#
# EC2 (written, not applied yet):
#   make k3s ENV=aws-dev       # install k3s + hardening on the inventory Terraform wrote
#   make harden ENV=aws-dev | patch ENV=aws-dev | patch-check ENV=aws-dev

ENV     ?= local-dev
WORKERS ?= 1
TF_DIR  := terraform/environments/$(ENV)
CLUSTER := $(shell sed -n 's/^ *default *= *"\(.*\)"/\1/p' $(TF_DIR)/variables.tf | head -1)
KCFG    := $(HOME)/.kube/$(CLUSTER).yaml
TF      := terraform -chdir=$(TF_DIR)
ANSIBLE := cd ansible && ansible-playbook -i inventories/$(CLUSTER).ini
NODES    = $$(docker ps -a --filter label=io.x-k8s.kind.cluster=$(CLUSTER) -q)

.PHONY: help guard-local guard-ec2 up argocd down repair status stop start k3s harden patch patch-check

help:
	@sed -n '1,13p' Makefile

guard-local:
	@[ "$(ENV)" = "local-dev" ] || { echo "this target is for local-dev only"; exit 1; }

guard-ec2:
	@[ "$(ENV)" != "local-dev" ] || { echo "kind nodes are containers: k3s/hardening/patching roles are for EC2 (ENV=aws-...)"; exit 1; }

up: guard-local
	$(TF) init -input=false >/dev/null
	$(TF) apply -input=false -auto-approve -var worker_count=$(WORKERS)
	KUBECONFIG=$(KCFG) kubectl wait --for=condition=Ready node --all --timeout=180s
	$(MAKE) argocd
	@echo "export KUBECONFIG=$(KCFG)"

# GitOps: Argo CD + Image Updater (pinned in platform/), then the root app for this env.
argocd: guard-local
	KUBECONFIG=$(KCFG) scripts/bootstrap-argocd.sh $(ENV)

# The kind provider errors on refresh when the cluster was deleted outside Terraform.
repair: guard-local
	$(TF) apply -input=false -auto-approve -refresh=false -replace=module.cluster.kind_cluster.this -var worker_count=$(WORKERS)

status: guard-local
	-docker ps -a --filter label=io.x-k8s.kind.cluster=$(CLUSTER) --format 'table {{.Names}}\t{{.Status}}'
	-KUBECONFIG=$(KCFG) kubectl get nodes -o wide

stop: guard-local
	docker stop $(NODES)

start: guard-local
	docker start $(NODES)
	@for i in $$(seq 1 60); do KUBECONFIG=$(KCFG) kubectl get nodes >/dev/null 2>&1 && break; sleep 2; done
	KUBECONFIG=$(KCFG) kubectl wait --for=condition=Ready node --all --timeout=180s

down: guard-local
	$(TF) destroy -input=false -auto-approve -var worker_count=$(WORKERS)

k3s: guard-ec2
	$(ANSIBLE) playbooks/site.yml

harden: guard-ec2
	$(ANSIBLE) playbooks/harden-k3s.yml

patch: guard-ec2
	$(ANSIBLE) playbooks/patch.yml

patch-check: guard-ec2
	$(ANSIBLE) playbooks/patch.yml --check
