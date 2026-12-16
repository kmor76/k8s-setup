PLAYBOOK_DIR := playbooks
INVENTORY ?= inventory/sample.yml
BECOME_ARGS ?= --ask-become-pass

# Ansible runner. Set ANSIBLE_DOCKER=1 to run Ansible inside the
# willhallonline/ansible Docker image via scripts/ansible-docker.sh.
ANSIBLE_DOCKER ?= 0
ifeq ($(ANSIBLE_DOCKER),1)
ANSIBLE := scripts/ansible-docker.sh
else
ANSIBLE :=
endif

ANSIBLE_PLAYBOOK ?= $(ANSIBLE) ansible-playbook
ANSIBLE_GALAXY ?= $(ANSIBLE) ansible-galaxy

# In Docker mode netaddr (used by the ansible.utils ipwrap filter) is installed
# into the host-persistent ./.ansible-deps directory; on a host install it is
# managed by pip directly and this step is a no-op.
PY_DEPS_INSTALL := true
ifeq ($(ANSIBLE_DOCKER),1)
PY_DEPS_INSTALL := $(ANSIBLE) python3 -m pip install \
	--target=/workspace/.ansible-deps --break-system-packages -q netaddr
endif

# Docker image for the Ansible runner.
DOCKER ?= docker
ANSIBLE_IMAGE ?= willhallonline/ansible:2.20-alpine-3.24

TF_DIR := terraform
TF_ARGS ?=
TF_INVENTORY ?= inventory/generated.yml

# Terraform binary. Set TF_DOCKER=1 to run Terraform inside the
# hashicorp/terraform Docker image via scripts/tf-docker.sh.
TF_DOCKER ?= 0
ifeq ($(TF_DOCKER),1)
TF := scripts/tf-docker.sh
else
TF := terraform
endif

.PHONY: deps lint deploy smoke reset argocd \
	tf-init tf-fmt tf-validate tf-plan tf-apply tf-destroy tf-output \
	ansible-image \
	up down

deps:
	$(ANSIBLE_GALAXY) collection install -r collections/requirements.yml
	$(PY_DEPS_INSTALL)

ansible-image:
	$(DOCKER) pull $(ANSIBLE_IMAGE)

lint:
	ansible-lint
	yamllint .

deploy:
	$(ANSIBLE_PLAYBOOK) $(PLAYBOOK_DIR)/site.yml -i $(INVENTORY) $(BECOME_ARGS)

smoke:
	$(ANSIBLE_PLAYBOOK) $(PLAYBOOK_DIR)/smoke.yml -i $(INVENTORY) $(BECOME_ARGS)

reset:
	$(ANSIBLE_PLAYBOOK) $(PLAYBOOK_DIR)/reset.yml -i $(INVENTORY) $(BECOME_ARGS)

argocd:
	$(ANSIBLE_PLAYBOOK) $(PLAYBOOK_DIR)/argocd.yml -i $(INVENTORY) $(BECOME_ARGS)

tf-init:
	$(TF) -chdir=$(TF_DIR) init

tf-fmt:
	$(TF) -chdir=$(TF_DIR) fmt -recursive

tf-validate: tf-init
	$(TF) -chdir=$(TF_DIR) validate

tf-plan: tf-init
	$(TF) -chdir=$(TF_DIR) plan $(TF_ARGS)

tf-apply: tf-init
	$(TF) -chdir=$(TF_DIR) apply $(TF_ARGS)

tf-destroy: tf-init
	$(TF) -chdir=$(TF_DIR) destroy $(TF_ARGS)

tf-output:
	$(TF) -chdir=$(TF_DIR) output

up: tf-apply
	$(MAKE) deploy INVENTORY=$(TF_INVENTORY)

down: tf-destroy
