# k8s-setup

Развёртывание кластера [k3s](https://k3s.io/) на удалённых машинах по SSH с
помощью Ansible. Terraform и Ansible запускаются в Docker, поэтому на хосте
достаточно Docker — устанавливать инструменты не нужно.

### Содержание
- [Что разворачивается](#что-разворачивается)
- [Quick Start (отдельный файл)](QUICKSTART.md)
- [Инфраструктура в Yandex Cloud (Terraform)](#инфраструктура-в-yandex-cloud-terraform)
- [Terraform в Docker](#terraform-в-docker)
- [Требования](#требования)
- [Быстрый старт](#быстрый-старт)
- [Ansible в Docker](#ansible-в-docker)
- [Поэтапная установка](#поэтапная-установка)
- [Что происходит при `site.yml`](#что-происходит-при-siteyml)
- [Доступ к кластеру](#доступ-к-кластеру)
- [ArgoCD (GitOps)](#argocd-gitops)
- [Добавление worker-узла](#добавление-worker-узла)
- [Удаление кластера](#удаление-кластера)
- [Структура репозитория](#структура-репозитория)
- [Версии и обновление](#версии-и-обновление)
- [Безопасность](#безопасность)
- [Лицензия](#лицензия)

При развёртывании инфраструктуры могут возникать проблемы и вопросы, для их решения [прочитайте FAQ](/docs/ru/faq.md).

## Что разворачивается

- **k3s** `v1.37.2+k3s1`: один control plane (`server`) и N workers (`agent`).
- **Calico** `v3.33.0` вместо flannel, инкапсуляция VXLAN.
- **ingress-nginx** `1.15.1`, доступ по IP через NodePort `30080`/`30443`.
- **local-path** — встроенный в k3s StorageClass, назначается default.
- Smoke-тесты: узлы, системные поды, PVC, приложение через Ingress.
- Playbook полного удаления кластера.

Топология, версии и все настраиваемые параметры находятся в файле [`inventory/sample.yml`](/inventory/sample.yml); версии компонентов зафиксированы (см. [`vendor.md`](docs/ru/vendor.md)).

## Инфраструктура в Yandex Cloud (Terraform)

В `terraform/` есть конфигурация, которая создаёт 3 ВМ в Yandex Cloud
(1 control plane + 2 worker), VPC, подсеть, security group и публичные IP.


Ansible не работает в Windows нативно. Используйте WSL, подробнее в [`docs/ru/wsl_guide.md`](/docs/ru/wsl_guide.md).

Для создаваемых машин нужно сгенерировать ssh ключи. [Подробнее здесь](/docs/ru/wsl_guide.md#ssh-key-generate).

```bash
export YC_TOKEN="$(yc iam create-token)"
export YC_CLOUD_ID="$(yc config get cloud-id)"
export YC_FOLDER_ID="$(yc config get folder-id)"

cp terraform/terraform.tfvars.example terraform/terraform.tfvars

scripts/tf-docker.sh -chdir=terraform init
scripts/tf-docker.sh -chdir=terraform plan
scripts/tf-docker.sh -chdir=terraform apply

scripts/ansible-docker.sh ansible-galaxy collection install -r collections/requirements.yml
scripts/ansible-docker.sh python3 -m pip install \
  --target=/workspace/.ansible-deps --break-system-packages -q netaddr

scripts/ansible-docker.sh ansible-playbook playbooks/site.yml -i inventory/generated.yml --ask-become-pass
scripts/ansible-docker.sh ansible-playbook playbooks/smoke.yml -i inventory/generated.yml --ask-become-pass
```
Или в Power Shell с использованием WSL
```powershell
yc init

$Env:YC_TOKEN=$(yc iam create-token --impersonate-service-account-id <service_account_id>)
$Env:YC_CLOUD_ID=$(yc config get cloud-id)
$Env:YC_FOLDER_ID=$(yc config get folder-id)

mkdir -p ~/.ssh
cp /mnt/c/Users/$USER/.ssh/id_ed25519 ~/.ssh/
chmod 600 ~/.ssh/id_ed25519

wsl -d Ubuntu
```

Дальше команды выполняются в WSL (Ubuntu) из корня репозитория:

```bash
scripts/tf-docker.sh -chdir=terraform init
scripts/tf-docker.sh -chdir=terraform plan
scripts/tf-docker.sh -chdir=terraform apply

sed -i -E "s|C:[^\"]*id_ed25519|/home/$USER/.ssh/id_ed25519|" inventory/generated.yml

scripts/ansible-docker.sh ansible-galaxy collection install -r collections/requirements.yml
scripts/ansible-docker.sh python3 -m pip install \
  --target=/workspace/.ansible-deps --break-system-packages -q netaddr

scripts/ansible-docker.sh ansible-playbook playbooks/site.yml -i inventory/generated.yml --ask-become-pass
scripts/ansible-docker.sh ansible-playbook playbooks/smoke.yml -i inventory/generated.yml --ask-become-pass
```

Полный цикл — последовательно: `scripts/tf-docker.sh -chdir=terraform apply`,
затем `site.yml` и `smoke.yml`.

После `apply` автоматически генерируется
`inventory/generated.yml`. Файл получает права `0666` (выставляются явным
`chmod`), чтобы его можно было редактировать на хосте, даже если Terraform
запускался в Docker (в контейнере он работает от root).

Подробности и описание переменных - в [`docs/ru/terraform_readme.md`](/docs/ru/terraform_readme.md).

## Terraform в Docker

Terraform выполняется внутри образа `hashicorp/terraform:1.9.8`, поэтому
устанавливать его на хост не нужно.

Команда запускается из корня репозитория: она монтирует репозиторий в
`/workspace`, SSH-ключи, `~/.terraformrc` и кэш провайдеров - по хостовым путям,
и пробрасывает переменные `YC_*`:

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

Чтобы не повторять длинный `docker run`, используйте готовый скрипт
`scripts/tf-docker.sh`:

```bash
scripts/tf-docker.sh -chdir=terraform init
scripts/tf-docker.sh -chdir=terraform plan
scripts/tf-docker.sh -chdir=terraform apply
scripts/tf-docker.sh -chdir=terraform destroy
```

Либо определите функцию в шелле и используйте её как обычный `terraform`:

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

## Требования

**Control node** (машина, откуда запускается установка):

- Docker — обязательное требование: Terraform и Ansible
  запускаются в образах `hashicorp/terraform:1.9.8` и
  `willhallonline/ansible:2.20-alpine-3.24`;
- Yandex Cloud CLI (`yc`) — для получения токена, `cloud-id` и `folder-id`
  (установка и `yc init` описаны в [`QUICKSTART.md`](/QUICKSTART.md));
- SSH-ключи (`~/.ssh/id_ed25519` по умолчанию) и `~/.terraformrc` с зеркалом
  провайдера (см. `terraform/.terraformrc.example`); генерация ключей также
  описана в [`QUICKSTART.md`](/QUICKSTART.md);
- опционально `ansible-lint` и `yamllint` — для локального линтинга.

**Managed nodes** (server и agents):

- Ubuntu или Debian, доступ в интернет;
- SSH-доступ по ключу;
- пользователь с `sudo` (у Terraform-инвентаря пользователь `deploy` имеет
  passwordless sudo — на запрос `BECOME password:` достаточно нажать Enter;
  для ручного инвентаря пароль может потребоваться);
- swap выключен (роль `prereq` не включает swap автоматически);
- открытые порты, если используется UFW/firewalld — роль `prereq` настраивает
  их автоматически при `manage_firewall: true`.

## Быстрый старт

```bash
# 1. Зависимости: коллекции Ansible и netaddr в ./.ansible-deps
scripts/ansible-docker.sh ansible-galaxy collection install -r collections/requirements.yml
scripts/ansible-docker.sh python3 -m pip install \
  --target=/workspace/.ansible-deps --break-system-packages -q netaddr

# 2. Инвентарь
cp inventory/sample.yml inventory/prod.yml
$EDITOR inventory/prod.yml   # адреса, ansible_user, путь к ключу

# 3. Развёртывание (пароль sudo будет запрошен)
scripts/ansible-docker.sh ansible-playbook playbooks/site.yml -i inventory/prod.yml --ask-become-pass

# 4. Проверки (можно запускать отдельно)
scripts/ansible-docker.sh ansible-playbook playbooks/smoke.yml -i inventory/prod.yml --ask-become-pass
```

Если ВМ созданы через Terraform, шаг с ручным инвентарём не нужен:
используйте сгенерированный `inventory/generated.yml`.

## Ansible в Docker

Плейбуки выполняются внутри образа `willhallonline/ansible:2.20-alpine-3.24`
(ansible-core 2.20). Команда запускается из корня репозитория: она монтирует
репозиторий и SSH-ключи (по тому же пути, что записан в
`inventory/generated.yml`), принудительно подключает `ansible.cfg` и перед
запуском доустанавливает `netaddr` (нужен фильтру `ansible.utils.ipwrap`):

```bash
docker run --rm -it \
  -w "$(pwd)" \
  -v "$(pwd)":"$(pwd)" \
  -v "$HOME/.ssh/":"$HOME/.ssh/" \
  -e ANSIBLE_CONFIG="$(pwd)/ansible.cfg" \
  willhallonline/ansible:2.20-alpine-3.24 \
  sh -c "pip install --break-system-packages --quiet netaddr && ansible-playbook playbooks/site.yml -i inventory/generated.yml"
```

Для других плейбуков поменяйте только последнюю команду:

```bash
# только проверки
... sh -c "pip install --break-system-packages --quiet netaddr && ansible-playbook playbooks/smoke.yml -i inventory/generated.yml"
# удаление кластера
... sh -c "pip install --break-system-packages --quiet netaddr && ansible-playbook playbooks/reset.yml -i inventory/generated.yml"
```

Замечания:

- Пользователь `deploy`, создаваемый Terraform, имеет passwordless sudo, поэтому
  на запрос `BECOME password:` достаточно нажать Enter. В неинтерактивных
  сценариях (CI) используйте `-i` вместо `-it` и направьте stdin в `/dev/null`.
- `--break-system-packages` нужен из-за PEP 668 в образе; `netaddr` — небольшой
  pure-Python пакет и ставится за секунды.
- `-v "$HOME/.ssh/":"$HOME/.ssh/"` пробрасывает ключи по абсолютному пути —
  именно его `inventory/generated.yml` хранит в `ansible_ssh_private_key_file`.
- `ANSIBLE_CONFIG` задан явно: смонтированный каталог считается world-writable,
  и без этого Ansible проигнорировал бы `ansible.cfg`.
- Тот же запуск доступен как скрипт `scripts/ansible-docker.sh` — он монтирует
  репозиторий и ключи, задаёт `ANSIBLE_CONFIG` и `PYTHONPATH=.ansible-deps`:

  ```bash
  scripts/ansible-docker.sh ansible-galaxy collection install -r collections/requirements.yml
  scripts/ansible-docker.sh python3 -m pip install \
    --target=/workspace/.ansible-deps --break-system-packages -q netaddr
  scripts/ansible-docker.sh ansible-playbook playbooks/site.yml -i inventory/generated.yml --ask-become-pass
  scripts/ansible-docker.sh ansible-playbook playbooks/smoke.yml -i inventory/generated.yml --ask-become-pass
  ```

### Поэтапная установка

Можно сначала поднять только control plane, а worker-узлы добавить позже:

```bash
scripts/ansible-docker.sh ansible-playbook playbooks/site.yml -i inventory/prod.yml \
  --ask-become-pass --limit cp1
```

Повторный запуск `site.yml` без `--limit` доустановит worker-узлы; роли
идемпотентны.

## Что происходит при `site.yml`

1. `prereq` — пакеты, sysctl, порты firewall.
2. `k3s_server` — установка k3s с `flannel-backend=none`,
   `disable-network-policy` и отключённым Traefik.
3. `k3s_agent` — установка и join worker-узлов.
4. `calico` — применение манифеста, ожидание `calico-node` и
   `calico-kube-controllers`, проверка CIDR пула.
5. `ingress_nginx` — применение манифеста, ожидание контроллера и admission
   jobs, проверка NodePort.
6. `local_path` — проверка StorageClass и назначение его default.
7. `smoke_test` — тестовый PVC, Deployment, Service, Ingress и HTTP-запрос.

## Доступ к кластеру

Kubeconfig по умолчанию остаётся на server:

```bash
# неинтерактивный SSH не читает ~/.bashrc, поэтому KUBECONFIG задаём явно
ssh deploy@10.0.0.10 'KUBECONFIG=~/.kube/config kubectl get nodes'
# либо интерактивная сессия с загруженным ~/.bashrc
ssh -t deploy@10.0.0.10 kubectl get nodes
```

Чтобы получить kubeconfig на control node, перезапустите `site.yml` с тегом
`kubeconfig` и `-e api_endpoint=$CP1_IP` (значение `fetch_kubeconfig` по
умолчанию уже `true`). В образе Ansible нет `kubectl`, а
`scripts/ansible-docker.sh` не монтирует `~/.kube`, поэтому используется
отдельный запуск от root с установкой `kubectl` и монтированием `~/.kube`
в `/root/.kube` — см.
[«Доставка kubeconfig из контейнера на хостовую машину»](/docs/ru/faq.md#доставка-kubeconfig-из-контейнера-на-хостовую-машину)
и шаг 6 в [`QUICKSTART.md`](/QUICKSTART.md).

При таком запуске kubeconfig из контейнера доставляется на хост в
`~/.kube/config`, а `server:` в нём сразу указывает на публичный IP `cp1`
(`-e api_endpoint=$CP1_IP`), поэтому ручная правка не требуется.

Доступ к приложениям:

```
http://<любой-node-ip>:30080
https://<любой-node-ip>:30443   # self-signed сертификат
```

## ArgoCD (GitOps)

Кластер может включать [ArgoCD](https://argo-cd.readthedocs.io/) для
gitops-деплоя. Устанавливается отдельно от базового развёртывания:

```bash
scripts/ansible-docker.sh ansible-playbook playbooks/argocd.yml -i inventory/generated.yml
```

Что делает плейбук (`playbooks/argocd.yml`, роль `roles/argocd`):

- применяет вендоренный манифест ArgoCD **v3.6.1** (`files/manifests/argocd/`);
- переводит сервис `argocd-server` в NodePort и включает `server.insecure`
  (UI по HTTP, без TLS-редиректа);
- задаёт пароль администратора: bcrypt-хеш кладётся в `argocd-secret`
  (генерируется через `htpasswd` из значения `argocd_admin_password`);
- создаёт демо-Application `demo`, который синхронизирует `argocd/apps/demo`
  (nginx Deployment + Service в namespace `demo`) из публичного
  GitHub-репозитория `argocd_repo_url`
  (`https://github.com/kmor76/k8s-setup.git`) и ждёт статуса `Synced/Healthy`.
  Репозиторий публичный, поэтому креды для доступа к нему не нужны.

Требуется:

- `argocd_admin_password` в инвентаре — для `inventory/generated.yml`
  задаётся в `terraform.tfvars` (`argocd_admin_password`), иначе плейбук
  завершится с ошибкой;
- порт NodePort (`argocd_server_nodeport`, по умолчанию `30090`) открыт:
  security group открывает его из значения `inventory/sample.yml`, role
  `prereq` — в UFW/firewalld.

Доступ к UI:

```
http://<любой-node-ip>:30090     # логин admin, пароль из argocd_admin_password
```

Удаление ArgoCD выполняется на сервере `cp1` (манифест рендерится туда в
`/tmp/argocd.yaml`, namespace `argocd` создаётся отдельно):

```bash
ssh -t deploy@<IP-сервера> 'sudo k3s kubectl delete -f /tmp/argocd.yaml --wait=false && \
  sudo k3s kubectl delete ns argocd demo'
```

## Добавление worker-узла

1. Добавьте хост в группу `agent` в инвентаре.
2. Запустите `site.yml` повторно — роли идемпотентны, новый узел получит токен
   с первого server автоматически.

Если токен задавался вручную, передайте его так:

```bash
scripts/ansible-docker.sh ansible-playbook playbooks/site.yml -i inventory/prod.yml \
  --ask-become-pass \
  -e token="$(ssh deploy@10.0.0.10 'sudo cat /var/lib/rancher/k3s/server/token')"
```

## Удаление кластера

```bash
scripts/ansible-docker.sh ansible-playbook playbooks/reset.yml -i inventory/prod.yml \
  --ask-become-pass
```

По умолчанию данные local-path сохраняются. Чтобы удалить и их:

```bash
scripts/ansible-docker.sh ansible-playbook playbooks/reset.yml -i inventory/prod.yml \
  --ask-become-pass -e reset_storage=true
```

## Структура репозитория

```
QUICKSTART.md               пошаговый quick start по развёртыванию с нуля
ansible.cfg                 настройки Ansible (become_ask_pass, пути)
docs/ru/terraform_readme.md инструкция по Terraform
docs/ru/vendor.md           версии и источники upstream
docs/ru/wsl_guide.md        гайд по WSL и созданию ssh-ключей для машин
docs/ru/docker.md           развёртывание инфраструктуры из Docker
docs/ru/faq.md              частые проблемы, вопросы и замечания
inventory/sample.yml        пример инвентаря
inventory/generated.yml     инвентарь, сгенерированный Terraform (не коммитится)
collections/requirements.yml коллекции Ansible
terraform/                  создание ВМ, сети и inventory в Yandex Cloud
terraform/.terraformrc.example пример ~/.terraformrc с зеркалом провайдера
terraform/terraform.tfvars.example пример переменных Terraform
scripts/tf-docker.sh        запуск Terraform в Docker (hashicorp/terraform)
scripts/ansible-docker.sh   запуск Ansible в Docker (willhallonline/ansible)
playbooks/site.yml          основной сценарий
playbooks/smoke.yml         только проверки
playbooks/reset.yml         удаление кластера
playbooks/argocd.yml        установка ArgoCD (GitOps)
roles/prereq                подготовка ОС и firewall (vendor)
roles/k3s_server            установка server (vendor)
roles/k3s_agent             установка agent (vendor)
roles/calico                установка Calico
roles/ingress_nginx         установка ingress-nginx
roles/argocd                установка ArgoCD
roles/local_path            проверка local-path
roles/smoke_test            smoke-тесты
files/manifests             vendor-манифесты Calico, ingress-nginx и ArgoCD
argocd/apps/demo            демо-приложение, синхронизируемое ArgoCD
```

## Версии и обновление

Версии зафиксированы:

- k3s — `k3s_version` в инвентаре;
- Calico — [`files/manifests/calico/calico.yaml.j2`](/files/manifests/calico/calico.yaml.j2) (см. [`vendor.md`](/docs/ru/vendor.md));
- ingress-nginx — [`files/manifests/ingress-nginx/deploy.yaml.j2`](/files/manifests/ingress-nginx/deploy.yaml.j2).

> **Совместимость ingress-nginx.** Контроллер `1.15.1` официально
> тестировался с Kubernetes `1.31`-`1.35`; на k3s `1.37` он работает, но
> находится вне официальной матрицы поддержки. Проект ingress-nginx находится
> в режиме поддержки (без активного развития). Для долгосрочной эксплуатации
> рассмотрите Traefik или реализацию Gateway API.

При обновлении Calico или ingress-nginx замените соответствующий манифест,
обновите [`vendor.md`](/docs/ru/vendor.md) и прогоните `site.yml` + `smoke.yml`
на тестовом стенде.
Обновление k3s выполняется изменением `k3s_version` и повторным запуском
`site.yml`.


## Безопасность

- Пароль sudo не хранится в репозитории — он запрашивается при запуске через
  `--ask-become-pass` (`become_ask_pass` в `ansible.cfg` закомментирован).
- `host_key_checking = False` удобно для одноразовых ВМ, но в постоянной
  инфраструктуре рекомендуется добавить ключи узлов в `known_hosts` и включить
  проверку.
- Реальные инвентари исключены из git (`.gitignore`), в репозитории остаётся
  только [`inventory/sample.yml`](/inventory/sample.yml); `inventory/generated.yml` тоже не коммитится.
- Terraform state (`terraform/terraform.tfstate`) и `terraform/terraform.tfvars`
  исключены из git.
- По умолчанию Terraform открывает SSH, k3s API и NodePort на `0.0.0.0/0`.
  Ограничьте `allowed_ssh_cidrs`, `allowed_api_cidrs` и
  `allowed_nodeport_cidrs` в `terraform.tfvars`.
- Манифесты и версии зафиксированы; см. [`vendor.md`](/docs/ru/vendor.md).

## Лицензия

Код основан на `k3s-io/k3s-ansible` (Apache-2.0). См. [`LICENSE`](/LICENSE) и [`vendor.md`](/docs/ru/vendor.md).
