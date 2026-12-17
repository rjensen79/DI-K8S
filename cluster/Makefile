# Deploy / tear down a clean Kubernetes cluster on vSphere with px-deploy.
# Adapted from the k8s-simple repo. Use the commands in the top-level Makefile (make deploy, make delete).
# ../scripts/deploy.sh and ../scripts/delete.sh call this file. They set the variables from ../.env and
# write the px-deploy settings file (DEFAULTS) from the VSPHERE_* values.
#
# Run 'make help' in this folder for the list of targets and variables.

# px-deploy finds its VMs with an unanchored "<NAME>-(master|node)" match across all of vCenter,
# so NAME must not be a suffix of any other VM name (for example "k8s" also matches "px-csi-k8s-master-1").
# Keep the default (<user>-di) or use a long, unique name.
NAME      ?= $(or $(CLUSTER_NAME),$(USER)-di)
TEMPLATE  ?= di-k8s
CLOUD     ?= vsphere
PXD_HOME  ?= $(HOME)/.px-deploy
PXD_IMAGE ?= px-deploy

BUILD_DIR := build
TF_MAIN   := $(BUILD_DIR)/vsphere-main.tf

# VM sizes. px-deploy has one size for all VMs, so tools/patch-main-tf.awk sets the worker size.
# The master size comes from the template, which "make prepare" writes from MASTER_CPU and MASTER_MEMORY.
# The scripts take these values from ../.env (WORKER_CPU, WORKER_MEMORY_GB, MASTER_CPU, MASTER_MEMORY_GB).
WORKER_CPU    ?= 8
WORKER_MEMORY ?= 32
MASTER_CPU    ?= 4
MASTER_MEMORY ?= 8

# SINGLE_NODE=true: one VM runs the control plane and the workloads (no worker VM).
# That VM gets the WORKER_* size. "make verify" removes the control-plane taint and sets the worker label.
SINGLE_NODE ?= false
ifeq ($(SINGLE_NODE),true)
  VM_NODES  := 0
  VM_CPU    := $(WORKER_CPU)
  VM_MEMORY := $(WORKER_MEMORY)
  NODES     ?= 1
else
  VM_NODES  := 1
  VM_CPU    := $(MASTER_CPU)
  VM_MEMORY := $(MASTER_MEMORY)
  NODES     ?= 2
endif

# Same container invocation as the px-deploy Makefile. DEFAULTS is the px-deploy settings file
# (it replaces ~/.px-deploy/defaults.yml inside the container).
TTY      := $(shell [ -t 0 ] && echo -it || echo -i)
PXD_BASE := DOCKER_CLI_HINTS=false docker run --network host $(TTY) -e PXDUSER=$(USER) --rm --name px-deploy.$$$$ \
	$(if $(DEFAULTS),-v $(DEFAULTS):/px-deploy/.px-deploy/defaults.yml) \
	-v $(PXD_HOME):/px-deploy/.px-deploy
PXD        := $(PXD_BASE) $(PXD_IMAGE) /root/go/bin/px-deploy
# For piping a script into 'connect': -it fails when stdin is not a terminal.
# create copies main.tf into tf-deployments/<NAME>, so only create needs the patched file.
PXD_CREATE := $(PXD_BASE) -v $(CURDIR)/$(TF_MAIN):/px-deploy/terraform/vsphere/main.tf:ro $(PXD_IMAGE) /root/go/bin/px-deploy
PXD_PIPE   := $(subst docker run --network host $(TTY) ,docker run --network host -i ,$(PXD))

KUBECONFIG_OUT := $(CURDIR)/$(NAME).kubeconfig
KUBECTL        := kubectl --kubeconfig $(KUBECONFIG_OUT)

.PHONY: FORCE help prepare deploy kubeconfig verify master-script connect delete status list
.DEFAULT_GOAL := help

# Lists every target that has a '## description' after it.
help: ## Show this help
	@echo "Usage: make <target> [NAME=$(NAME)] [DEFAULTS=<px-deploy settings file>]"
	@echo
	@echo "Targets:"
	@awk -F':.*## ' '/^[a-zA-Z_-]+:.*## / {printf "  %-16s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

$(TF_MAIN): tools/patch-main-tf.awk FORCE
	@mkdir -p $(BUILD_DIR)
	@docker run --rm $(PXD_IMAGE) cat /px-deploy/terraform/vsphere/main.tf > $@.orig
	@awk -v cpu=$(WORKER_CPU) -v mem=$(WORKER_MEMORY) -f tools/patch-main-tf.awk $@.orig > $@
	@grep -q 'role == "master" ? var.vsphere_cpu : $(WORKER_CPU)' $@ || { echo "could not patch the CPU count in $@"; exit 1; }
	@grep -q 'role == "master" ? var.vsphere_memory : $(WORKER_MEMORY)' $@ || { echo "could not patch the memory in $@"; exit 1; }
	@rm -f $@.orig

# The px-deploy template: 1 worker (nodes: 1, or nodes: 0 when SINGLE_NODE=true), no node scripts. Only kubeadm Kubernetes and Flannel.
prepare: $(TF_MAIN) ## Patch the vSphere terraform (worker size) and write the px-deploy template
	@mkdir -p $(PXD_HOME)/templates
	@printf '%s\n' \
	  'description: Clean kubeadm Kubernetes cluster on vSphere (1 master, 1 worker, no add-ons). Written by DI-K8S.' \
	  'scripts: []' \
	  'cloud: vsphere' \
	  'platform: k8s' \
	  '# Workers. The master is extra.' \
	  'nodes: $(VM_NODES)' \
	  'vsphere_cpu: $(VM_CPU)' \
	  'vsphere_memory: $(VM_MEMORY)' > $(PXD_HOME)/templates/$(TEMPLATE).yml
	@echo "Template written: $(PXD_HOME)/templates/$(TEMPLATE).yml"

# Extra px-deploy create flags, e.g. CREATE_ARGS=--ignore_version when the image is older than the latest release.
CREATE_ARGS ?=

deploy: prepare ## Create the cluster and write ./<NAME>.kubeconfig
	$(PXD_CREATE) create --name=$(NAME) --template=$(TEMPLATE) --cloud=$(CLOUD) $(CREATE_ARGS)
	$(MAKE) kubeconfig NAME=$(NAME)

# create returns once terraform is done; nodes may still be bootstrapping (can take >10 min), so retry.
KUBECONFIG_TRIES ?= 40
KUBECONFIG_WAIT  ?= 30

kubeconfig: ## (Re)fetch the kubeconfig for an existing deployment
	@for i in $$(seq 1 $(KUBECONFIG_TRIES)); do \
		$(PXD) kubeconfig --name=$(NAME) && break; \
		[ $$i -eq $(KUBECONFIG_TRIES) ] && { echo "kubeconfig still unavailable after $(KUBECONFIG_TRIES) tries"; exit 1; }; \
		echo "master not ready yet ($$i/$(KUBECONFIG_TRIES)), retrying in $(KUBECONFIG_WAIT)s..."; \
		sleep $(KUBECONFIG_WAIT); \
	done
	@# kubeadm names everything kubernetes / kubernetes-admin; rename so deployments do not collide
	sed -E 's/^( *-? *(name|cluster|user)|current-context): kubernetes(-admin)?(@kubernetes)?$$/\1: pxd-$(NAME)/' \
		$(PXD_HOME)/kubeconfig/$(NAME).1 > $(KUBECONFIG_OUT)
	chmod 600 $(KUBECONFIG_OUT)
	@echo "Kubeconfig written to $(KUBECONFIG_OUT)"

# The kubeconfig can exist before the worker has joined and before the CNI is ready.
VERIFY_TRIES ?= 60
VERIFY_WAIT  ?= 30

verify: ## Wait until all NODES nodes are Ready and the kube-system pods run
	@for i in $$(seq 1 $(VERIFY_TRIES)); do \
		ready=$$($(KUBECTL) get nodes --no-headers 2>/dev/null | awk '$$2 == "Ready"' | wc -l); \
		[ $$ready -ge $(NODES) ] && break; \
		[ $$i -eq $(VERIFY_TRIES) ] && { echo "Only $$ready of $(NODES) nodes Ready after $(VERIFY_TRIES) tries"; $(KUBECTL) get nodes; exit 1; }; \
		echo "$$ready of $(NODES) nodes Ready ($$i/$(VERIFY_TRIES)), retrying in $(VERIFY_WAIT)s..."; \
		sleep $(VERIFY_WAIT); \
	done
	@if [ "$(SINGLE_NODE)" = true ]; then \
		echo "Single node: remove the control-plane taint and set the worker label"; \
		$(KUBECTL) taint nodes --all node-role.kubernetes.io/control-plane- 2>/dev/null || true; \
		$(KUBECTL) label nodes --all node-role.kubernetes.io/worker=worker --overwrite; \
	fi
	$(KUBECTL) wait pod --all -n kube-system --for=condition=Ready --timeout=300s
	$(KUBECTL) get nodes -o wide

# A SCRIPT can hold secrets (a kubeconfig, S3 keys), so make does not print the command.
master-script: ## Run the local file SCRIPT=<file> or the command CMD='<cmd>' on the master of <NAME>
	@if [ -n "$(SCRIPT)" ]; then \
		[ -f "$(SCRIPT)" ] || { echo "$(SCRIPT) not found"; exit 1; }; \
		$(PXD_PIPE) connect --name=$(NAME) "bash -s" < "$(SCRIPT)"; \
	elif [ -n "$(CMD)" ]; then \
		$(PXD) connect --name=$(NAME) "$(CMD)"; \
	else \
		echo "usage: make master-script SCRIPT=<file> | CMD='<cmd>'"; exit 1; \
	fi

connect: ## SSH to the master node of deployment <NAME>
	$(PXD) connect --name=$(NAME)

# vSphere destroy sometimes fails with 'Invalid datastore path' and succeeds on retry.
delete: ## Destroy the cluster VMs and remove the local kubeconfig
	$(PXD) destroy --name=$(NAME) || $(PXD) destroy --name=$(NAME)
	rm -f $(KUBECONFIG_OUT) $(PXD_HOME)/kubeconfig/$(NAME).*

status: ## Show the status of deployment <NAME>
	$(PXD) status --name=$(NAME)

list: ## List all deployments
	$(PXD) list
