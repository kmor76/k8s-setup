### Содержание
- [Terraform: k3s инфраструктура в Yandex Cloud](#terraform-k3s-инфраструктура-в-yandex-cloud)
- [Аутентификация](#аутентификация)
- [Переменные](#переменные)
- [Выходы](#выходы)
- [Сгенерированный инвентарь](#сгенерированный-инвентарь)
- [Прерываемые виртуальные машины](#прерываемые-виртуальные-машины)
- [Примечания по безопасности](#примечания-по-безопасности)
- [Удаление инфраструктуры](#удаление-инфраструктуры)

# Terraform: k3s инфраструктура в Yandex Cloud

Каталог `/terraform` создает инфраструктуру для плейбуков Ansible в корне репозитория:

- сеть и подсеть VPC (`10.0.0.0/24` по умолчанию);
- группа безопасности для SSH, API k3s, входящих NodePorts и внутрикластерного трафика;
- одна управляющая виртуальная машина (`cp1`) и две агентские виртуальные машины (`w1`, `w2`);
- статические публичные IP-адреса;
- сгенерированный инвентарный список Ansible в `../inventory/generated.yml`.

По умолчанию на виртуальных машинах используется Ubuntu 24.04 LTS, `standard-v3`, 2 виртуальных ЦП, 4 ГБ оперативной памяти и жесткий диск на 50 ГБ. Все значения можно изменить. 

Публичные IP-адреса по умолчанию являются **статическими**:
Зарезервированный адрес остается действительным после перезапуска виртуальной машины, поэтому сгенерированный инвентарный список и все ссылки на основе адресов продолжают работать (динамические IP-адреса могут быть переназначены, что приведет к тому, что узел станет недоступен по старому адресу). Статические адреса потребляют квоту папки `vpc.externalStaticAddresses.count` и, благодаря `deletion_protection`, сохраняются после выполнения команды `terraform destroy`.

## Аутентификация

Провайдер считывает учетные данные из переменных среды:

```bash
export YC_TOKEN="$(yc iam create-token)"
export YC_CLOUD_ID="$(yc config get cloud-id)"
export YC_FOLDER_ID="$(yc config get folder-id)"
```

`YC_TOKEN` недолговечен. При необходимости обновляйте его перед каждым запуском Terraform.
`cloud_id` и `folder_id` также можно указать в `terraform.tfvars` вместо
переменных среды.


> Если виртуальные машины только что были созданы, подождите 30-60 секунд перед первым запуском Ansible,
>чтобы завершились процессы SSH и cloud-init.

Пользователь создается с помощью cloud-config `user-data` и получает права sudo без пароля.  Если вы не хотите, чтобы вам предлагалось ввести пароль с помощью `--ask-become-pass`, выполните следующую команду:

```bash
scripts/ansible-docker.sh ansible-playbook playbooks/site.yml -i inventory/generated.yml
```

## Переменные

| Переменная | По умолчанию | Описание |
|---|---|---|
| `cloud_id` | `null` | Cloud ID; возвращается к `YC_CLOUD_ID` |
| `folder_id` | `null` | Folder ID; возвращается к `YC_FOLDER_ID` |
| `zone` | `ru-central1-a` | Зона доступности |
| `cluster_name` | `k3s` | Префикс для имён ресурсов |
| `agent_count` | `2` | Количество VM агентов |
| `network_name` | `k3s-net` | Имя сети VPC |
| `subnet_name` | `k3s-subnet` | Имя подсети |
| `subnet_cidr` | `10.0.0.0/24` | CIDR подсети |
| `ssh_user` | `deploy` | Создаваемый пользователь на VM |
| `ssh_public_key_path` | `~/.ssh/id_ed25519.pub` | Публичный ssh ключ на VM |
| `ssh_private_key_path` | `~/.ssh/id_ed25519` | Закрытый ключ записанный в инвентарь |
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
| `argocd_repo_url` | `https://github.com/kmor76/k8s-setup.git` | Public Git repository ArgoCD syncs the demo Application from (HTTPS, no credentials), written to the generated inventory |
| `allowed_ssh_cidrs` | `["0.0.0.0/0"]` | CIDRs allowed to use SSH |
| `allowed_api_cidrs` | `["0.0.0.0/0"]` | CIDRs allowed to use the k3s API |
| `allowed_nodeport_cidrs` | `["0.0.0.0/0"]` | CIDRs allowed to use NodePorts |

## Выходы

| Выход | Описание |
|---|---|
| `nodes` | Роль, публичный IP, частный IP и команда SSH для каждого узла |
| `server_public_ip` | Публичный IP-адрес `cp1` |
| `agent_public_ips` | Публичные IP-адреса узлов-агентов |
| `inventory_file` | Путь к сгенерированному инвентарному списку Ansible |

Полезные команды:

```bash
scripts/tf-docker.sh -chdir=terraform output
scripts/tf-docker.sh -chdir=terraform output -json nodes
scripts/tf-docker.sh -chdir=terraform output server_public_ip
```

## Сгенерированный инвентарь

Файл `../inventory/generated.yml` создается Terraform и игнорируется git.
Он получает права `0666`: при запуске Terraform в Docker файл принадлежит root, и такой режим позволяет редактировать его на хосте обычным пользователем. Права выставляются явным `chmod` в ресурсе `terraform_data.inventory_permissions`: `local_file` не меняет права существующего файла, а режим из `file_permission` при создании обрезается umask.
Это полный список ресурсов: общие переменные k3s, Calico и ingress-nginx взяты из `../inventory/sample.yml`, а хосты, публичные и частные IP-адреса - из созданных виртуальных машин.

У каждого хоста есть два адреса:

```yaml
cp1:
  ansible_host: <public IP>   # используется Ansible через SSH
  private_ip: <private IP>    # используется k3s и Calico внутри VPC
```

Конечная точка API k3s - это частный IP-адрес `cp1`; публичный IP-адрес добавлен в `tls-san`, чтобы при необходимости можно было использовать `kubectl` за пределами VPC.   
Если вы измените адреса виртуальных машин или заново создадите инфраструктуру, повторно запустите  `terraform apply`, чтобы обновить инвентарь.

## Прерываемые виртуальные машины

Прерываемые виртуальные машины обходятся дешевле, но «Яндекс Облако» может остановить их в любой момент.
Прерываемый управляющий уровень не рекомендуется использовать в стабильном кластере, поскольку etcd чувствителен к внезапным отключениям. Чтобы обеспечить стабильность `cp1`, сэкономив при этом на
рабочих узлах:

```hcl
server_preemptible = false
agent_preemptible  = true
```

## Примечания по безопасности

По умолчанию SSH, API k3s и NodePorts открыты для доступа по адресу `0.0.0.0/0`. Ограничивать
  `allowed_ssh_cidrs`, `allowed_api_cidrs` и `allowed_nodeport_cidrs` для
  производственной среды.
- Статические публичные IP-адреса зарезервированы по умолчанию и потребляют квоту
  `vpc.externalStaticAddresses.count`. Поскольку у них есть
  `deletion_protection`, они сохраняются при выполнении команды `terraform destroy` — освободите адрес
  явно, сняв флаг или удалив ресурс. Набор
  `use_static_public_ips = false`, чтобы вернуться к динамическим IP-адресам (в этом случае
инвентарь обновляется при каждом выполнении `terraform apply`).
- Состояние Terraform хранится локально в `terraform.tfstate` и игнорируется
git. Для использования в команде или в CI настройте удаленный бэкенд (например,
 объектное хранилище Яндекса) перед первым `apply`.

## Удаление инфраструктуры

```bash
scripts/tf-docker.sh -chdir=terraform destroy
```

Команда `terraform destroy` удаляет виртуальные машины, сеть VPC, подсеть, группу безопасности и зарезервированные публичные IP-адреса.  Сгенерированный файл инвентаризации также удаляется. 

Если вы хотите удалить только k3s, но оставить виртуальные машины, сначала воспользуйтесь плейбуком Ansible reset:

```bash
scripts/ansible-docker.sh ansible-playbook playbooks/reset.yml -i inventory/generated.yml \
  --ask-become-pass
```

