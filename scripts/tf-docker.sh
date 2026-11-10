#!/usr/bin/env bash
# Run Terraform inside the hashicorp/terraform Docker image, so Terraform is
# not required on the host.
#
# What is wired up:
#   - the current directory (repository root) is mounted at /workspace and is
#     the working directory, so `-chdir=terraform` and paths like
#     ../inventory/generated.yml keep working;
#   - the host ~/.ssh is mounted read-only at /root/.ssh so the provider can
#     read the SSH keys referenced by ssh_public_key_path/ssh_private_key_path
#     (pathexpand("~/.ssh/..."));
#   - ~/.terraformrc (e.g. the Yandex provider mirror) is mounted read-only at
#     /root/.terraformrc;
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

# SSH keys are read by the provider via ~/.ssh/* (pathexpand).
if [ -d "${HOME}/.ssh" ]; then
  volumes+=(-v "${HOME}/.ssh":/root/.ssh:ro)
fi

# ~/.terraformrc may point Terraform to the Yandex provider mirror.
if [ -f "${HOME}/.terraformrc" ]; then
  volumes+=(-v "${HOME}/.terraformrc":/root/.terraformrc:ro)
fi

# Keep the provider cache on the host so `init` does not re-download.
mkdir -p "${HOME}/.cache/terraform"
volumes+=(-v "${HOME}/.cache/terraform":/root/.cache/terraform)

exec "${DOCKER}" run --rm -i \
  "${volumes[@]}" \
  -e YC_TOKEN -e YC_CLOUD_ID -e YC_FOLDER_ID -e YC_ZONE \
  -w /workspace \
  "${IMAGE}" "$@"
