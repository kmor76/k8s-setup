PLAYBOOK_DIR := playbooks
INVENTORY ?= inventory/sample.yml
BECOME_ARGS ?= --ask-become-pass

TF_DIR := terraform
TF_ARGS ?=
TF_INVENTORY ?= inventory/generated.yml

.PHONY: deps lint deploy smoke reset \
	tf-init tf-fmt tf-validate tf-plan tf-apply tf-destroy tf-output \
	up down

deps:
	ansible-galaxy collection install -r collections/requirements.yml

lint:
	ansible-lint
	yamllint .

deploy:
	ansible-playbook $(PLAYBOOK_DIR)/site.yml -i $(INVENTORY) $(BECOME_ARGS)

smoke:
	ansible-playbook $(PLAYBOOK_DIR)/smoke.yml -i $(INVENTORY) $(BECOME_ARGS)

reset:
	ansible-playbook $(PLAYBOOK_DIR)/reset.yml -i $(INVENTORY) $(BECOME_ARGS)

tf-init:
	terraform -chdir=$(TF_DIR) init

tf-fmt:
	terraform -chdir=$(TF_DIR) fmt -recursive

tf-validate: tf-init
	terraform -chdir=$(TF_DIR) validate

tf-plan: tf-init
	terraform -chdir=$(TF_DIR) plan $(TF_ARGS)

tf-apply: tf-init
	terraform -chdir=$(TF_DIR) apply $(TF_ARGS)

tf-destroy: tf-init
	terraform -chdir=$(TF_DIR) destroy $(TF_ARGS)

tf-output:
	terraform -chdir=$(TF_DIR) output

up: tf-apply
	$(MAKE) deploy INVENTORY=$(TF_INVENTORY)

down: tf-destroy
