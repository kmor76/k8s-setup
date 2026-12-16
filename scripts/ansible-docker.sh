#!/usr/bin/env bash
# Run Ansible tooling inside the willhallonline/ansible Docker image, so
# Ansible is not required on the host.
#
# Wired up:
#   - the current directory (repository root) is mounted at /workspace and is
#     the working directory, so ansible.cfg, ./roles and ./collections resolve
#     exactly as on a host install;
#   - the container runs as uid 1000 (the image's default user "ansible"), so
#     files created on the mounted repository keep the host ownership;
#   - the host ~/.ssh is mounted read-only at /home/ansible/.ssh (covers the
#     "~/.ssh/..." key path in inventory/sample.yml) and at the same absolute
#     path $HOME/.ssh (covers inventory/generated.yml, which stores the
#     absolute key path);
#   - python dependencies are taken from ./.ansible-deps (PYTHONPATH). netaddr,
#     required by the ansible.utils.ipwrap filter, is installed there with the
#     command below and persists across runs.
#
# Usage (from the repository root):
#   scripts/ansible-docker.sh ansible-galaxy collection install -r collections/requirements.yml
#   scripts/ansible-docker.sh python3 -m pip install \
#     --target=/workspace/.ansible-deps --break-system-packages -q netaddr
#   scripts/ansible-docker.sh ansible-playbook playbooks/site.yml -i inventory/sample.yml
#   scripts/ansible-docker.sh ansible-playbook playbooks/smoke.yml -i inventory/generated.yml
#   scripts/ansible-docker.sh ansible all -i inventory/generated.yml -m ping
#   scripts/ansible-docker.sh ansible-galaxy collection list
#
# Overrides:
#   ANSIBLE_IMAGE            docker image (default: willhallonline/ansible:2.20-alpine-3.24)
#   ANSIBLE_DOCKER_USER      "uid:gid" to run as (default: 1000:1000)
#   DOCKER                   docker binary (default: docker)

set -euo pipefail

IMAGE="${ANSIBLE_IMAGE:-willhallonline/ansible:2.20-alpine-3.24}"
DOCKER="${DOCKER:-docker}"
RUN_USER="${ANSIBLE_DOCKER_USER:-1000:1000}"

volumes=(-v "$(pwd)":/workspace)

# SSH keys: "~/.ssh/..." in sample.yml, absolute path in generated.yml.
if [ -d "${HOME}/.ssh" ]; then
  volumes+=(-v "${HOME}/.ssh":/home/ansible/.ssh:ro)
  volumes+=(-v "${HOME}/.ssh":"${HOME}/.ssh":ro)
fi

exec "${DOCKER}" run --rm -i \
  -u "${RUN_USER}" \
  -e PYTHONPATH=/workspace/.ansible-deps \
  -e ANSIBLE_CONFIG=/workspace/ansible.cfg \
  "${volumes[@]}" \
  -w /workspace \
  "${IMAGE}" "$@"