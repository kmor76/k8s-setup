# Terraform: k3s infrastructure in Yandex Cloud

This directory creates the infrastructure for the Ansible playbooks in the
repository root:

- VPC network and subnet (`10.0.0.0/24` by default);
- security group for SSH, the k3s API, ingress NodePorts and intra-cluster
  traffic;
- one control-plane VM (`cp1`) and two agent VMs (`w1`, `w2`);
- static public IP addresses;
- a generated Ansible inventory at `../inventory/generated.yml`.

The VMs use Ubuntu 24.04 LTS, `standard-v3`, 2 vCPU, 4 GB RAM and a 50 GB HDD
by default. All values are configurable. Public IPs are **static** by default:
a reserved address stays valid across VM restarts, so the generated inventory
and any Address-based references keep working (dynamic IPs can be reassigned,
making a node unreachable via its old address). Static addresses consume the
`vpc.externalStaticAddresses.count` folder quota and, with `deletion_protection`,
survive `terraform destroy`.

## Requirements

- Terraform >= 1.6, **or** Docker (run Terraform in the
  `hashicorp/terraform` image, see below);
- Yandex Cloud CLI (`yc`) for obtaining credentials, optional but convenient;
- an existing SSH key pair;
- access to the Yandex Cloud folder where the resources will be created.

`.terraform.lock.hcl` is committed to pin provider versions. It currently
contains package hashes for `linux_amd64`; on another platform run
`terraform providers lock` once to add the missing hashes.

## Running Terraform in Docker (no Terraform install)

If `terraform` is not installed on the host, run it inside the
`hashicorp/terraform:1.9.8` image instead. Run the following command from the
repository root. It mounts the repository at `/workspace` (the working
directory), the SSH keys, `~/.terraformrc` and the provider cache at the host
`$HOME` paths, and forwards the `YC_*` environment variables:

```bash
docker run --rm -i \
  -v "$(pwd)":/workspace \
  -v "$HOME/.ssh":"$HOME/.ssh":ro \
  -v "$HOME/.terraformrc":"$HOME/.terraformrc":ro \
  -v "$HOME/.cache/terraform":"$HOME/.cache/terraform" \
  -e HOME="$HOME" \
  -e YC_TOKEN -e YC_CLOUD_ID -e YC_FOLDER_ID -e YC_ZONE \
  -w /workspace \
  hashicorp/terraform:1.9.8 \
  -chdir=terraform plan
```

To avoid repeating the long `docker run`, define a shell function and use it
like plain `terraform`:

```bash
tf() {
  docker run --rm -i \
    -v "$PWD":/workspace \
    -v "$HOME/.ssh":"$HOME/.ssh":ro \
    -v "$HOME/.terraformrc":"$HOME/.terraformrc":ro \
    -v "$HOME/.cache/terraform":"$HOME/.cache/terraform" \
    -e HOME="$HOME" \
    -e YC_TOKEN -e YC_CLOUD_ID -e YC_FOLDER_ID -e YC_ZONE \
    -w /workspace \
    hashicorp/terraform:1.9.8 "$@"
}

tf -chdir=terraform init
tf -chdir=terraform plan
tf -chdir=terraform apply
tf -chdir=terraform destroy
```

Notes:

- `--rm -i` removes the container on exit; `-i` keeps stdin open so the `apply`
  confirmation prompt works.
- `-e HOME="$HOME"` passes the host home directory, and the volumes are mounted
  at the same host `$HOME` paths: without it HOME inside the image would be
  `/root`, so `pathexpand("~/.ssh/...")` would write `/root/.ssh/...` paths (not
  valid on the host) into `inventory/generated.yml`. The wrapper
  `../scripts/tf-docker.sh` already does this.
- The provider cache lives on the host at `~/.cache/terraform`, so `init` does
  not re-download providers. Replace the image with e.g.
  `hashicorp/terraform:1.11.1` if needed.
- Only the repository is mounted into the container, so save plan files inside
  the mounted directory (e.g. `-out=terraform/plan.tfplan`), not under `/tmp`.
- The same invocation is available as `../scripts/tf-docker.sh` or through the
  Makefile with `TF_DOCKER=1`:

  ```bash
  make tf-plan TF_DOCKER=1
  make tf-apply TF_DOCKER=1
  make up TF_DOCKER=1
  ```

## Authentication

The provider reads credentials from environment variables:

```bash
export YC_TOKEN="$(yc iam create-token)"
export YC_CLOUD_ID="$(yc config get cloud-id)"
export YC_FOLDER_ID="$(yc config get folder-id)"
```

`YC_TOKEN` is short-lived. Refresh it before each Terraform run if necessary.
`cloud_id` and `folder_id` can also be set in `terraform.tfvars` instead of
environment variables.

## Quick start

```bash
cd terraform

cp terraform.tfvars.example terraform.tfvars
$EDITOR terraform.tfvars

terraform init
terraform plan
terraform apply
```

After `apply` the inventory is written to `../inventory/generated.yml`. Return
to the repository root and run Ansible:

```bash
cd ..
make deploy INVENTORY=inventory/generated.yml
make smoke INVENTORY=inventory/generated.yml
```

Or use the combined Makefile target:

```bash
make up          # terraform apply + make deploy with the generated inventory
make smoke INVENTORY=inventory/generated.yml
```

> If the VMs were just created, wait 30-60 seconds before the first Ansible
> run so that SSH and cloud-init have finished starting.

The user is created by `user-data` cloud-config and gets passwordless sudo. If
you do not want to be prompted by `--ask-become-pass`, run:

```bash
make deploy INVENTORY=inventory/generated.yml BECOME_ARGS=
```

## Variables

| Variable | Default | Description |
|---|---|---|
| `cloud_id` | `null` | Cloud ID; falls back to `YC_CLOUD_ID` |
| `folder_id` | `null` | Folder ID; falls back to `YC_FOLDER_ID` |
| `zone` | `ru-central1-a` | Availability zone |
| `cluster_name` | `k3s` | Prefix for resource names |
| `agent_count` | `2` | Number of agent VMs |
| `network_name` | `k3s-net` | VPC network name |
| `subnet_name` | `k3s-subnet` | Subnet name |
| `subnet_cidr` | `10.0.0.0/24` | Subnet CIDR |
| `ssh_user` | `deploy` | User created on the VMs |
| `ssh_public_key_path` | `~/.ssh/id_ed25519.pub` | Public key installed on the VMs |
| `ssh_private_key_path` | `~/.ssh/id_ed25519` | Private key written to the inventory |
| `image_family` | `ubuntu-2404-lts` | Image family |
| `platform_id` | `standard-v3` | Compute platform |
| `vm_cores` | `2` | vCPUs per VM |
| `vm_memory` | `4` | RAM per VM, GB |
| `vm_core_fraction` | `100` | Guaranteed vCPU share, percent |
| `disk_size_gb` | `50` | Boot disk size, GB |
| `disk_type` | `network-hdd` | Boot disk type |
| `server_preemptible` | `true` | Preemptible control plane |
| `agent_preemptible` | `true` | Preemptible agents |
| `use_static_public_ips` | `true` | Reserve static public IPs (default; keeps IPs across VM restarts) |
| `argocd_admin_password` | `""` | ArgoCD admin password written to the generated inventory |
| `allowed_ssh_cidrs` | `["0.0.0.0/0"]` | CIDRs allowed to use SSH |
| `allowed_api_cidrs` | `["0.0.0.0/0"]` | CIDRs allowed to use the k3s API |
| `allowed_nodeport_cidrs` | `["0.0.0.0/0"]` | CIDRs allowed to use NodePorts |

## Outputs

| Output | Description |
|---|---|
| `nodes` | Role, public IP, private IP and SSH command for every node |
| `server_public_ip` | Public IP of `cp1` |
| `agent_public_ips` | Public IPs of the agent nodes |
| `inventory_file` | Path to the generated Ansible inventory |

Useful commands:

```bash
terraform output
terraform output -json nodes
terraform output server_public_ip
```

## Generated inventory

`../inventory/generated.yml` is created by Terraform and is ignored by git.
It is a complete inventory: common k3s, Calico and ingress-nginx variables are
taken from `../inventory/sample.yml`, while hosts, public IPs and private IPs
come from the created VMs.

Each host has two addresses:

```yaml
cp1:
  ansible_host: <public IP>   # used by Ansible over SSH
  private_ip: <private IP>    # used by k3s and Calico inside the VPC
```

The k3s API endpoint is the private IP of `cp1`; the public IP is added to
`tls-san` so `kubectl` can be used from outside the VPC if needed.

If you change VM addresses or recreate the infrastructure, re-run
`terraform apply` to regenerate the inventory.

## Preemptible VMs

Preemptible VMs are cheaper, but Yandex Cloud can stop them at short notice.
A preemptible control plane is not recommended for a stable cluster because
etcd is sensitive to abrupt shutdowns. To keep `cp1` stable while saving on
workers:

```hcl
server_preemptible = false
agent_preemptible  = true
```

## Security notes

- By default SSH, the k3s API and NodePorts are open to `0.0.0.0/0`. Restrict
  `allowed_ssh_cidrs`, `allowed_api_cidrs` and `allowed_nodeport_cidrs` for a
  production setup.
- Static public IPs are reserved by default and consume the
  `vpc.externalStaticAddresses.count` quota. Because they have
  `deletion_protection`, they survive `terraform destroy` — release an address
  explicitly by unsetting the flag or removing the resource. Set
  `use_static_public_ips = false` to fall back to dynamic IPs (then the
  inventory is refreshed on each `terraform apply`).
- Terraform state is stored locally in `terraform.tfstate` and is ignored by
  git. For team use or CI, configure a remote backend (for example, Yandex
  Object Storage) before the first `apply`.

## Destroying the infrastructure

```bash
cd terraform
terraform destroy
```

Or from the repository root:

```bash
make down
```

`terraform destroy` removes the VMs, the VPC network, the subnet, the security
group and the reserved public IPs. The generated inventory file is removed as
well.

If you only want to remove k3s but keep the VMs, use the Ansible reset playbook
first:

```bash
make reset INVENTORY=inventory/generated.yml
```

## Troubleshooting

- **`terraform init` cannot find the provider.** Check network access to the
  Terraform Registry and the provider version in `versions.tf`.
- **`Invalid index` for `yandex_vpc_address`.** Ensure
  `use_static_public_ips` is consistent between plan and apply.
- **Ansible cannot connect.** Check `terraform output nodes`, the security
  group rules, and that `ssh_user` matches the key installed on the VMs.
- **`kubectl` works only from inside the VPC.** The generated inventory uses
  the private IP as `api_endpoint`; use the public IP with a matching
  `tls-san`, or connect through an SSH tunnel.
