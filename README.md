# k8s-setup

Развёртывание кластера [k3s](https://k3s.io/) на удалённых машинах по SSH с
помощью Ansible.

### Содержание
- [Что разворачивается](#что-разворачивается)
- [Инфраструктура в Yandex Cloud (Terraform)](#инфраструктура-в-yandex-cloud-terraform)
- [Запуск Terraform в Docker (без установки Terraform)](#запуск-terraform-в-docker-без-установки-terraform)
- [Требования](#требования)
- [Быстрый старт](#быстрый-старт)
- [Запуск Ansible в Docker (без установки Ansible)](#запуск-ansible-в-docker-без-установки-ansible)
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

make tf-init
make tf-plan
make tf-apply

make deploy INVENTORY=inventory/generated.yml
make smoke INVENTORY=inventory/generated.yml
```
Или в Power Shell с использованием WSL
```bash
yc init 

$Env:YC_TOKEN=$(yc iam create-token --impersonate-service-account-id <service_account_id>)
$Env:YC_CLOUD_ID=$(yc config get cloud-id)
$Env:YC_FOLDER_ID=$(yc config get folder-id)

make tf-init
make tf-plan
make tf-apply

mkdir -p ~/.ssh
cp /mnt/c/Users/$USER/.ssh/id_ed25519 ~/.ssh/
chmod 600 ~/.ssh/id_ed25519

sed -i -E "s|C:[^\"]*id_ed25519|/home/$USER/.ssh/id_ed25519|" inventory/generated.yml

wsl -d Ubuntu

ANSIBLE_CONFIG=./ansible.cfg make deploy INVENTORY=inventory/generated.yml

ANSIBLE_CONFIG=./ansible.cfg make smoke INVENTORY=inventory/generated.yml

# Для установки Argo CD использовать следующую команду, предварительно указав токен, юзера и пароль Argo в generated.yml
ANSIBLE_CONFIG=./ansible.cfg ANSIBLE_HOST_KEY_CHECKING=False make argocd INVENTORY=inventory/generated.yml BECOME_ARGS=
```


Или одной командой: `make up` (apply + deploy).   

После `terraform apply` автоматически генерируется
`inventory/generated.yml`.

Подробности и описание переменных - в [`docs/terraform_readme.md`](/docs/ru/terraform_readme.md).

### Запуск Terraform в Docker (без установки Terraform)

Если Terraform не установлен на машине, достаточно Docker - конфигурация
выполняется внутри образа `hashicorp/terraform:1.9.8`.

Следующая команда
запускается из корня репозитория: она монтирует репозиторий в `/workspace`, SSH-ключи, `~/.terraformrc` и кэш провайдеров - по хостовым путям, и пробрасывает переменные `YC_*`:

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

Чтобы не повторять длинный `docker run`, определите функцию в шелле и
используйте её как обычный `terraform`:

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

**Control node** (машина, откуда запускается Ansible):

- Python 3.10+ и `ansible-core >= 2.15` (Ansible 8+) **или** Docker (запуск
  Ansible в образе `willhallonline/ansible`, см. «Запуск Ansible в Docker»);
- `netaddr` (`pip install netaddr`) — нужен для фильтра `ansible.utils.ipwrap`;
- коллекции из `collections/requirements.yml`;
- опционально `ansible-lint` и `yamllint` для `make lint`;
- опционально Terraform >= 1.6 и Yandex Cloud CLI (`yc`) для создания ВМ
  в Yandex Cloud.

**Managed nodes** (server и agents):

- Ubuntu или Debian, доступ в интернет;
- SSH-доступ по ключу;
- пользователь с `sudo` (пароль вводится интерактивно);
- swap выключен (роль `prereq` не включает swap автоматически);
- открытые порты, если используется UFW/firewalld — роль `prereq` настраивает
  их автоматически при `manage_firewall: true`.

## Быстрый старт

```bash
# 1. Зависимости
make deps                    # или: ansible-galaxy collection install -r collections/requirements.yml
pip install netaddr

# 2. Инвентарь
cp inventory/sample.yml inventory/prod.yml
$EDITOR inventory/prod.yml   # адреса, ansible_user, путь к ключу

# 3. Развёртывание (пароль sudo будет запрошен)
make deploy INVENTORY=inventory/prod.yml

# 4. Проверки (можно запускать отдельно)
make smoke INVENTORY=inventory/prod.yml
```

Прямой запуск без Makefile:

```bash
ansible-playbook playbooks/site.yml -i inventory/prod.yml --ask-become-pass
```

Если ВМ созданы через Terraform, шаг с ручным инвентарём не нужен:
используйте сгенерированный `inventory/generated.yml`.

### Запуск Ansible в Docker (без установки Ansible)

Если Ansible не установлен на машине, достаточно Docker — плейбуки
выполняются внутри образа `willhallonline/ansible:latest` (ansible-core 2.21).
Команда запускается из корня репозитория: она монтирует репозиторий и SSH-ключи
(по тому же пути, что записан в `inventory/generated.yml`), принудительно
подключает `ansible.cfg` и перед запуском доустанавливает `netaddr`
(нужен фильтру `ansible.utils.ipwrap`):

```bash
docker run --rm -it \
  -w "$(pwd)" \
  -v "$(pwd)":"$(pwd)" \
  -v "$HOME/.ssh/":"$HOME/.ssh/" \
  -e ANSIBLE_CONFIG="$(pwd)/ansible.cfg" \
  willhallonline/ansible:latest \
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
- Тот же запуск доступен как скрипт `scripts/ansible-docker.sh` или через
  Makefile с флагом `ANSIBLE_DOCKER=1`:

  ```bash
  make deps ANSIBLE_DOCKER=1
  make deploy ANSIBLE_DOCKER=1 INVENTORY=inventory/generated.yml
  make smoke  ANSIBLE_DOCKER=1 INVENTORY=inventory/generated.yml
  ```

### Поэтапная установка

Можно сначала поднять только control plane, а worker-узлы добавить позже:

```bash
ansible-playbook playbooks/site.yml -i inventory/prod.yml --ask-become-pass \
  --limit cp1
```

Повторный запуск `site.yml` без `--limit` доустановит worker-узлы; роли
идемпотентны.

## Что происходит при `site.yml`

1. `prereq` — пакеты, sysctl, проверка swap, порты firewall.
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

Чтобы получить kubeconfig на control node (нужен локальный `kubectl`), можно
перезапустить `site.yml` с тегом `kubeconfig` (значение `fetch_kubeconfig` по
умолчанию уже `true`):

```bash
ansible-playbook playbooks/site.yml -i inventory/generated.yml \
  --tags kubeconfig -e fetch_kubeconfig=true -e api_endpoint=84.201.133.60
```

При запуске Ansible в Docker kubeconfig из контейнера доставляется на хост
в `~/.kube/config` — см. [«Доставка kubeconfig из контейнера на хостовую
машину»](/docs/ru/faq.md#доставка-kubeconfig-из-контейнера-на-хостовую-машину)
в FAQ. В обоих случаях адрес `server:` в kubeconfig нужно заменить на
публичный IP (по умолчанию в инвентаре приватный IP, недоступный с хоста).

Доступ к приложениям:

```
http://<любой-node-ip>:30080
https://<любой-node-ip>:30443   # self-signed сертификат
```

## ArgoCD (GitOps)

Кластер может включать [ArgoCD](https://argo-cd.readthedocs.io/) для
gitops-деплоя. Устанавливается отдельно от базового развёртывания:

```bash
make argocd INVENTORY=inventory/generated.yml BECOME_ARGS=
```

Что делает плейбук (`playbooks/argocd.yml`, роль `roles/argocd`):

- применяет вендоренный манифест ArgoCD **v3.6.1** (`files/manifests/argocd/`);
- переводит сервис `argocd-server` в NodePort и включает `server.insecure`
  (UI по HTTP, без TLS-редиректа);
- задаёт пароль администратора: bcrypt-хеш кладётся в `argocd-secret`
  (генерируется через `htpasswd` из значения `argocd_admin_password`);
- регистрирует Git-репозиторий: логин и пароль
  (`argocd_repo_username`, `argocd_repo_password`) помещаются в Secret
  `argocd-repo-creds` для доступа по HTTPS;
- создаёт демо-Application `demo`, который синхронизирует `argocd/apps/demo`
  (nginx Deployment + Service в namespace `demo`) из этого репозитория и
  ждёт статуса `Synced/Healthy`.

Требуется:

- `argocd_admin_password` в инвентаре — для `inventory/generated.yml`
  задаётся в `terraform.tfvars` (`argocd_admin_password`), иначе плейбук
  завершится с ошибкой;
- доступ к Git-репозиторию по HTTPS: `argocd_repo_username` и
  `argocd_repo_password` в инвентаре (для `inventory/generated.yml`
  задаются в `terraform.tfvars`), иначе плейбук завершится с ошибкой;
- порт NodePort (`argocd_server_nodeport`, по умолчанию `30090`) открыт:
  security group открывает его из значения `inventory/sample.yml`, role
  `prereq` — в UFW/firewalld.

Доступ к UI:

```
http://<любой-node-ip>:30090     # логин admin, пароль из argocd_admin_password
```

Удаление ArgoCD (вместе с demo-приложением):

```bash
k3s kubectl delete -f files/manifests/argocd/install.yaml.j2 --wait=false
k3s kubectl delete ns demo
```

## Добавление worker-узла

1. Добавьте хост в группу `agent` в инвентаре.
2. Запустите `site.yml` повторно — роли идемпотентны, новый узел получит токен
   с первого server автоматически.

Если токен задавался вручную, передайте его так:

```bash
ansible-playbook playbooks/site.yml -i inventory/prod.yml --ask-become-pass \
  -e token="$(ssh deploy@10.0.0.10 'sudo cat /var/lib/rancher/k3s/server/token')"
```

## Удаление кластера

```bash
make reset INVENTORY=inventory/prod.yml
```

По умолчанию данные local-path сохраняются. Чтобы удалить и их:

```bash
ansible-playbook playbooks/reset.yml -i inventory/prod.yml \
  --ask-become-pass -e reset_storage=true
```

## Структура репозитория

```
ansible.cfg                 настройки Ansible (become_ask_pass, пути)
docs/ru/terraform_readme.md инструкция по Terraform
docs/ru/vendor.md           версии и источники upstream
docs/ru/wsl_guide.md        гайд по WSL и созданию ssh-ключей для машин
docs/ru/docker.md           развёртывание инфраструктуры из Docker
docs/ru/faq.md              частые проблемы, вопросы и замечания
inventory/sample.yml        пример инвентаря
inventory/generated.yml     инвентарь, сгенерированный Terraform (не коммитится)
terraform/                  создание ВМ, сети и inventory в Yandex Cloud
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
> находится вне официальной матрицы поддержки. Проект ingress-nginx переведён
> в режим поддержки до марта 2026 года. Для долгосрочной эксплуатации
> рассмотрите Traefik или реализацию Gateway API.

При обновлении Calico или ingress-nginx замените соответствующий манифест,
обновите [`vendor.md`](/docs/ru/vendor.md) и прогоните `site.yml` + `smoke.yml`
на тестовом стенде.
Обновление k3s выполняется изменением `k3s_version` и повторным запуском
`site.yml`.


## Безопасность

- Пароль sudo не хранится в репозитории - Ansible спрашивает его при запуске
  (`become_ask_pass = True`).
- `host_key_checking = False` удобно для одноразовых ВМ, но в постоянной
  инфраструктуре рекомендуется добавить ключи узлов в `known_hosts` и включить
  проверку.
- Реальные инвентари исключены из git (`.gitignore`), в репозитории остаётся
  только [`inventory/sample.yml`](/inventory/sample.yml); `inventory/generated.yml` тоже не коммитится.
- Terraform state (`terraform/terraform.tfstate`) и `terraform.tfvars`
  исключены из git.
- По умолчанию Terraform открывает SSH, k3s API и NodePort на `0.0.0.0/0`.
  Ограничьте `allowed_ssh_cidrs`, `allowed_api_cidrs` и
  `allowed_nodeport_cidrs` в `terraform.tfvars`.
- Манифесты и версии зафиксированы; см. [`vendor.md`](/docs/ru/vendor.md).

## Лицензия

Код основан на `k3s-io/k3s-ansible` (Apache-2.0). См. [`LICENSE`](/LICENSE) и [`vendor.md`](/docs/ru/vendor.md).
