PLAYBOOK_DIR := playbooks
INVENTORY ?= inventory/sample.yml
BECOME_ARGS ?= --ask-become-pass

.PHONY: deps lint deploy smoke reset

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
