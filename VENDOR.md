# Vendored sources

This repository is based on the upstream project
[k3s-io/k3s-ansible](https://github.com/k3s-io/k3s-ansible) (Apache-2.0).

## Ansible roles

- Upstream commit: `5f06791694c0d9dc63f1271dba21bf3497446d93`
- Commit date: 2026-10-08
- Vendored paths: `roles/prereq`, `roles/k3s_server`, `roles/k3s_agent`
- Also vendored: `LICENSE`, `.ansible-lint`, `.yamllint`,
  `collections/requirements.yml`

Local changes on top of upstream:

- `roles/prereq`: opened Calico VXLAN (`4789/udp`) and ingress-nginx
  NodePorts (`30080/tcp`, `30443/tcp`) for UFW, firewalld and nftables; the
  Ubuntu package task retries while `unattended-upgrades` holds the apt lock.
- `roles/k3s_server`: the kubeconfig fetch/merge block is guarded by the
  `fetch_kubeconfig` variable (default `true`; this repository sets `false`).
- `roles/k3s_server/defaults`: added the `fetch_kubeconfig` default.

`airgap`, `raspberrypi` and `upgrade` roles are intentionally not vendored.

## Kubernetes manifests

| Component | Version | Source | Upstream SHA256 |
|---|---|---|---|
| Calico | v3.33.0 | https://raw.githubusercontent.com/projectcalico/calico/v3.33.0/manifests/calico.yaml | `2de8f47595fb9c41b3f47d7b767a1f8e72ecf84057af834738ff12689a234da5` |
| ingress-nginx | controller-v1.15.1 | https://raw.githubusercontent.com/kubernetes/ingress-nginx/controller-v1.15.1/deploy/static/provider/baremetal/deploy.yaml | `16b9b62df45b8ed8f1ecaed0341d583b3360e4b63c41fe00413f6a1fa2f95bec` |
| ArgoCD | v3.6.1 | https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.1/manifests/install.yaml | `7be23ca7d9ca3d3074dee8332f1ca92a933b990cee7c9cf22cf3843ee8c2913e` |

Local changes:

- `files/manifests/calico/calico.yaml.j2`: `CALICO_IPV4POOL_CIDR`,
  `CALICO_IPV4POOL_VXLAN`, `CALICO_IPV4POOL_IPIP` and
  `IP_AUTODETECTION_METHOD` are templated from inventory variables.
- `files/manifests/ingress-nginx/deploy.yaml.j2`: the controller Service
  NodePorts are templated.

## Pinned component versions

- k3s: `v1.37.2+k3s1`
- Calico: `v3.33.0`
- ingress-nginx: `1.15.1`
- ArgoCD: `v3.6.1`

## Pinned Ansible collections

`collections/requirements.yml` pins versions compatible with
ansible-core >= 2.15:

- `community.general` `10.7.0`
- `ansible.posix` `2.1.0`
- `ansible.utils` `5.1.2`
