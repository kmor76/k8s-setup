### Содержание
- [Вендоризированные исходники](#вендоризированные-исходники)
- [Роли Ansible](#роли-ansible)
- [Манифесты Kubernetes](#манифесты-kubernetes)
- [Закрепленные версии компонентов](#закрепленные-версии-компонентов)
- [Закреплённые коллекции Ansible](#закреплённые-коллекции-ansible)


# Вендоризированные исходники

Этот репозиторий основан на исходном проекте
[k3s-io/k3s-ansible](https://github.com/k3s-io/k3s-ansible) (Apache-2.0).

## Роли Ansible

- Исходный коммит: `5f06791694c0d9dc63f1271dba21bf3497446d93`
- Дата фиксации: 2026-10-08
- Вендоризированные пути: `roles/prereq`, `roles/k3s_server`, `roles/k3s_agent`
- Также скопированы из upstream: `LICENSE`, `.ansible-lint`, `.yamllint`,
  `collections/requirements.yml`

Локальные изменения поверх апстрима:

- `roles/prereq`: открытые порты Calico VXLAN (`4789/udp`) и NodePort-ы для ingress-nginx (`30080/tcp`, `30443/tcp`) для UFW, firewalld and nftables; добавлены повторные попытки для задачи установки пакетов в Ubuntu на случай, если блокировка apt удерживается процессом `unattended-upgrades`.
- `roles/k3s_server`: блок получения и слияния kubeconfig теперь выполняется только при включенной переменной `fetch_kubeconfig` (в апстриме по умолчанию `true`).
- `roles/k3s_server/defaults`: добавлено значение по умолчанию для переменной `fetch_kubeconfig`.

Роли `airgap`, `raspberrypi` и `upgrade` намеренно не были скопированы.

## Манифесты Kubernetes

| Компонент | Версия | Исходник | Контрольная сумма SHA256 |
|---|---|---|---|
| Calico | v3.33.0 | https://raw.githubusercontent.com/projectcalico/calico/v3.33.0/manifests/calico.yaml | `2de8f47595fb9c41b3f47d7b767a1f8e72ecf84057af834738ff12689a234da5` |
| ingress-nginx | controller-v1.15.1 | https://raw.githubusercontent.com/kubernetes/ingress-nginx/controller-v1.15.1/deploy/static/provider/baremetal/deploy.yaml | `16b9b62df45b8ed8f1ecaed0341d583b3360e4b63c41fe00413f6a1fa2f95bec` |
| ArgoCD | v3.6.1 | https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.1/manifests/install.yaml | `7be23ca7d9ca3d3074dee8332f1ca92a933b990cee7c9cf22cf3843ee8c2913e` |

Локальные изменения:

- [`files/manifests/calico/calico.yaml.j2`](/files/manifests/calico/calico.yaml.j2): `CALICO_IPV4POOL_CIDR`,
  `CALICO_IPV4POOL_VXLAN`, `CALICO_IPV4POOL_IPIP` и
  `IP_AUTODETECTION_METHOD` шаблоны из переменных инвентаризации.
- [`files/manifests/ingress-nginx/deploy.yaml.j2`](/files/manifests/ingress-nginx/deploy.yaml.j2):  шаблон для Service контроллера
  NodePorts.

## Закрепленные версии компонентов

- k3s: `v1.37.2+k3s1`
- Calico: `v3.33.0`
- ingress-nginx: `1.15.1`
- ArgoCD: `v3.6.1`

## Закреплённые коллекции Ansible

[`collections/requirements.yml`](/collections/requirements.yml) закрепляет версии, совместимые с ansible-core >= 2.15:

- `community.general` `10.7.0`
- `ansible.posix` `2.1.0`
- `ansible.utils` `5.1.2`
