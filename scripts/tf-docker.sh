#!/usr/bin/env bash
# Run Terraform inside the hashicorp/terraform Docker image, so Terraform is
# not required on the host.
#
# What is wired up:
#   - the current directory (repository root) is mounted at /workspace and is
#     the working directory, so `-chdir=terraform` and paths like
#     ../inventory/generated.yml keep working;
#   - HOME is set to the host home directory, so pathexpand("~/.ssh/...")
#     resolves to the host key paths both inside and outside the container and
#     the generated inventory stores a path that is valid on the host;
#   - the host ~/.ssh is mounted read-only at the same absolute path $HOME/.ssh
#     (and at /root/.ssh for compatibility) so the provider can read the SSH
#     keys referenced by ssh_public_key_path/ssh_private_key_path;
#   - ~/.terraformrc (e.g. the Yandex provider mirror) is mounted read-only at
#     /root/.terraformrc and selected via TF_CLI_CONFIG_FILE;
#   - the provider cache ~/.cache/terraform is shared with the container, so
#     `init` does not re-download providers every run;
#   - YC_TOKEN, YC_CLOUD_ID, YC_FOLDER_ID and YC_ZONE are passed through from
#     the environment.
#
# Usage (from the repository root):
#   scripts/tf-docker.sh version
#   scripts/tf-docker.sh -chdir=terraform init
#   scripts/tf-docker.sh -chdir=terraform plan
#   scripts/tf-docker.sh -chdir=terraform apply
#   scripts/tf-docker.sh -chdir=terraform destroy
#
# Overrides:
#   TF_IMAGE  docker image (default: hashicorp/terraform:1.9.8)
#   DOCKER    docker binary (default: docker)

set -euo pipefail

IMAGE="${TF_IMAGE:-hashicorp/terraform:1.9.8}"
DOCKER="${DOCKER:-docker}"

volumes=(-v "$(pwd)":/workspace)

# SSH keys are read by the provider via ~/.ssh/* (pathexpand with HOME set to
# the host home). Mount read-only at the same absolute path and, for
# compatibility, at /root/.ssh as well.
if [ -d "${HOME}/.ssh" ]; then
  volumes+=(-v "${HOME}/.ssh":"${HOME}/.ssh":ro)
  volumes+=(-v "${HOME}/.ssh":/root/.ssh:ro)
fi

# ~/.terraformrc may point Terraform to the Yandex provider mirror.
if [ -f "${HOME}/.terraformrc" ]; then
  volumes+=(-v "${HOME}/.terraformrc":/root/.terraformrc:ro)
fi

# Keep the provider cache on the host so `init` does not re-download.
mkdir -p "${HOME}/.cache/terraform"
volumes+=(-v "${HOME}/.cache/terraform":"${HOME}/.cache/terraform")

exec "${DOCKER}" run --rm -i \
  "${volumes[@]}" \
  -e HOME="${HOME}" \
  -e TF_CLI_CONFIG_FILE=/root/.terraformrc \
  -e YC_TOKEN -e YC_CLOUD_ID -e YC_FOLDER_ID -e YC_ZONE \
  -w /workspace \
  "${IMAGE}" "$@"
