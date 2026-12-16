# Работа с k8s-setup через Docker

Все инструменты - [Terraform](https://www.terraform.io/), [Ansible](https://docs.ansible.com/) -
запускаются внутри Docker-образов, поэтому **на хосте ничего кроме Docker не требуется**.
Гайд охватывает полный цикл:

1. запуск Terraform в Docker (создание ВМ в Yandex Cloud);
2. запуск плейбука установки k3s в Docker;
3. запуск плейбука получения kubeconfig в Docker;
4. запуск плейбука установки ArgoCD в Docker.

Все команды выполняются **из корня репозитория**.

### Содержание
- [Предварительные требования](#предварительные-требования)
- [Переменные окружения (для Terraform)](#переменные-окружения-для-terraform)
- [Переменные конфигурации](#переменные-конфигурации)
- [Шаг 1. Запуск Terraform в Docker](#шаг-1-запуск-terraform-в-docker)
- [Шаг 2. Запуск плейбука установки k3s в Docker](#шаг-2-запуск-плейбука-установки-k3s-в-docker)
- [Шаг 3. Запуск плейбука получения kubeconfig в Docker](#шаг-3-запуск-плейбука-получения-kubeconfig-в-docker)
- [Шаг 4. Запуск плейбука установки ArgoCD в Docker](#шаг-4-запуск-плейбука-установки-argocd-в-docker)
- [Полный цикл по шагам и сворачивание](#полный-цикл-по-шагам-и-сворачивание)
- [Управление ВМ через `yc` (без Docker)](#управление-вм-через-yc-без-docker)
- [Сводка: образы и обёртки](#сводка-образы-и-обёртки)

## Предварительные требования

Требования к машине, с которой запускается установка (control node):

| Требование | Детали |
|---|---|
| [Docker](https://docs.docker.com/engine/install/) | любой поддерживаемый вариант (Docker Engine, Docker Desktop); версия не принципиальна |
| Terraform / Ansible | **не нужны** — запускаются в образах `hashicorp/terraform:1.9.8` и `willhallonline/ansible:2.20-alpine-3.24` (образы скачиваются автоматически при первом запуске) |
| Yandex Cloud CLI (`yc`) | нужен только для получения OAuth-токена; если его нет — принимательский токен кластера Yandex Cloud (получается по инструкции Yandex) можно подставить в `YC_TOKEN` вручную |
| SSH-ключи | пара `~/.ssh/id_ed25519(.pub)` по умолчанию; публичный ключ Terraform ставит на ВМ, приватный использует Ansible для подключения к узлам |
| `~/.terraformrc` | конфигурация с зеркалом провайдера `yandex-cloud/yandex`; без неё `terraform init` в контейнере не найдёт провайдера. Монтируется в контейнер по хостовому пути (`"$HOME/.terraformrc"`, см. шаг 1). Пример — `terraform/.terraformrc.example`: скопируйте его в `~/.terraformrc` |
| Доступ к Git-репозиторию ArgoCD | не требуется: демо-приложение синхронизируется из публичного репозитория `argocd_repo_url` (по умолчанию `https://github.com/kmor76/k8s-setup.git`) по HTTPS без кредов |

### Переменные окружения (для Terraform)

Переменные `YC_*` **не персистентны** — экспортируйте их перед каждым вызовом
Terraform:

```bash
export YC_TOKEN="$(yc iam create-token)"
export YC_CLOUD_ID="$(yc config get cloud-id)"
export YC_FOLDER_ID="$(yc config get folder-id)"
export YC_ZONE="ru-central1-a"
```

### Переменные конфигурации

Два файла отвечают за настройку развёртывания:

> **`~/.terraformrc`** — зеркало провайдера. Готовый пример лежит в репозитории
> (`terraform/.terraformrc.example`); скопируйте его на control node:
> `cp terraform/.terraformrc.example ~/.terraformrc`. Он настраивает
> `terraform init` на зеркало `https://terraform-mirror.yandexcloud.net/` —
> без этого шаг 1 не найдёт провайдера `yandex-cloud/yandex`.

**1. `terraform/terraform.tfvars`** — параметры инфраструктуры. Скопируйте пример
и отредактируйте:

```bash
cp terraform/terraform.tfvars.example terraform/terraform.tfvars
$EDITOR terraform/terraform.tfvars
```

Ключевые переменные:

| Переменная | Значение по умолчанию | Описание |
|---|---|---|
| `zone` | `ru-central1-a` | зона размещения ВМ |
| `cluster_name` | `k3s` | префикс имён ресурсов |
| `agent_count` | `2` | число worker-узлов |
| `ssh_user` | `deploy` | Linux-пользователь на ВМ |
| `ssh_public_key_path` / `ssh_private_key_path` | `~/.ssh/id_ed25519.pub` / `~/.ssh/id_ed25519` | пути к SSH-ключам |
| `vm_cores`, `vm_memory`, `disk_size_gb`, `disk_type` | `2`, `4`, `50`, `network-hdd` | размеры ВМ |
| `server_preemptible`, `agent_preemptible` | `true` | прерываемые ВМ (дешевле, но облако может их остановить) |
| `use_static_public_ips` | `true` | статические публичные IP по умолчанию: зарезервированный адрес переживает перезапуск/пересоздание ВМ (динамический IP может «утечь», и узел станет недоступен по старому адресу). Расходует квоту `vpc.externalStaticAddresses.count`; с `deletion_protection` переживает `terraform destroy` |
| `argocd_admin_password` | `""` | пароль администратора ArgoCD; записывается в `inventory/generated.yml`. **Задайте его до шага 4**, иначе плейбук ArgoCD завершится с ошибкой |
| `argocd_repo_url` | `https://github.com/kmor76/k8s-setup.git` | публичный Git-репозиторий, из которого ArgoCD синхронизирует демо-приложение; записывается в `inventory/generated.yml`. Креды не нужны |
| `allowed_ssh_cidrs`, `allowed_api_cidrs`, `allowed_nodeport_cidrs` | `["0.0.0.0/0"]` | CIDR для SSH, k3s API и NodePort (для безопасности стоит ограничить) |

**2. `inventory/sample.yml`** — единый источник общих переменных Ansible.
Terraform читает его и генерирует `inventory/generated.yml`, переопределяя только
адреса, пользователя, путь к ключу, пароль ArgoCD и URL Git-репозитория.
Здесь настраиваются:

| Переменная | Значение по умолчанию | Описание |
|---|---|---|
| `k3s_version` | `v1.37.2+k3s1` | версия k3s |
| `cni`, `ingress_*_nodeport` | `calico`, `30080`/`30443` | CNI и NodePort ingress-nginx |
| `argocd_namespace`, `argocd_version`, `argocd_server_nodeport` | `argocd`, `v3.6.1`, `30090` | настройки ArgoCD |
| `argocd_repo_url` | `https://github.com/kmor76/k8s-setup.git` | публичный Git-репозиторий для демо-приложения (креды не нужны) |
| `argocd_app_name`, `argocd_app_path`, `argocd_app_namespace` | `demo`, `argocd/apps/demo`, `demo` | демо-Application |
| `fetch_kubeconfig` | `true` | доставлять kubeconfig на control node (см. шаг 3) |

## Шаг 1. Запуск Terraform в Docker

Контейнер запускается из корня репозитория. Он монтирует репозиторий в
`/workspace` (рабочая директория), а SSH-ключи, `~/.terraformrc` и кэш
провайдеров — по хостовым путям (см. `HOME` ниже), и пробрасывает переменные
`YC_*`:

```bash
export YC_TOKEN="$(yc iam create-token)"
export YC_CLOUD_ID="$(yc config get cloud-id)"
export YC_FOLDER_ID="$(yc config get folder-id)"
export YC_ZONE="ru-central1-a"

# инициализация (скачивает провайдера — один раз)
docker run --rm -i \
  -v "$(pwd)":/workspace \
  -v "$HOME/.ssh":"$HOME/.ssh":ro \
  -v "$HOME/.terraformrc":"$HOME/.terraformrc":ro \
  -v "$HOME/.cache/terraform":"$HOME/.cache/terraform" \
  -e HOME="$HOME" \
  -e YC_TOKEN -e YC_CLOUD_ID -e YC_FOLDER_ID -e YC_ZONE \
  -w /workspace \
  hashicorp/terraform:1.9.8 \
  -chdir=terraform init

# план — что будет создано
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

# применение — создаёт ВМ, сеть и inventory/generated.yml
docker run --rm -i \
  -v "$(pwd)":/workspace \
  -v "$HOME/.ssh":"$HOME/.ssh":ro \
  -v "$HOME/.terraformrc":"$HOME/.terraformrc":ro \
  -v "$HOME/.cache/terraform":"$HOME/.cache/terraform" \
  -e HOME="$HOME" \
  -e YC_TOKEN -e YC_CLOUD_ID -e YC_FOLDER_ID -e YC_ZONE \
  -w /workspace \
  hashicorp/terraform:1.9.8 \
  -chdir=terraform apply
```

Замечания:

- `-e HOME="$HOME"` передаёт домашний каталог хоста, и вольюмы монтируются по
  **тем же хостовым путям** (`"$HOME/.ssh"`, `"$HOME/.terraformrc"`,
  `"$HOME/.cache/terraform"`): без этого внутри образа `HOME=/root`, ключи лежали
  бы в `/root/.ssh`, и в сгенерированном `inventory/generated.yml` путь к ключу
  получился бы `/root/.ssh/id_ed25519`, недоступный ни на хосте, ни в
  Ansible-контейнере (шаг 2 упал бы с `no such identity: /root/.ssh/id_ed25519:
  Permission denied`).
- `--rm -i` — контейнер удаляется после завершения; `-i` держит stdin открытым,
  поэтому confirm-промпт `apply` работает.
- Кэш провайдеров лежит на хосте в `~/.cache/terraform` — повторный `init` ничего
  не скачивает.
- В контейнер смонтирован только репозиторий, поэтому файл плана сохраняйте
  внутри смонтированной папки, например `-out=terraform/plan.tfplan`.
- `terraform.tfvars` и state исключены из git (см. `.gitignore`).

Чтобы не повторять длинный `docker run`, определите shell-функцию и используйте
её как обычный `terraform`:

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
```

Те же команды доступны как скрипт `scripts/tf-docker.sh` (он подставляет все
вольюмы и переменные `YC_*` за вас):

```bash
scripts/tf-docker.sh -chdir=terraform init
scripts/tf-docker.sh -chdir=terraform plan
scripts/tf-docker.sh -chdir=terraform apply
```

**После успешного `apply`:**
- создан инвентарь `inventory/generated.yml` (сервер `cp1`, агенты `w1`, `w2`;
  переменные общего назначения взяты из `inventory/sample.yml`);
- файл получает права `0666` явным `chmod` (ресурс
  `terraform_data.inventory_permissions`), поэтому его можно свободно
  редактировать на хосте, хотя владельцем остаётся root: `local_file` не
  меняет права существующего файла, а режим при создании обрезается umask;
- публичные адреса ВМ можно посмотреть:

```bash
tf -chdir=terraform output
# или
scripts/tf-docker.sh -chdir=terraform output
```

Запишите публичный IP сервера `cp1` — он понадобится на шаге 3.

## Шаг 2. Запуск плейбука установки k3s в Docker

После создания ВМ разверните кластер. Команда запускается из корня репозитория:
она монтирует репозиторий и SSH-ключи (по тому же абсолютному пути, что записан
в `inventory/generated.yml`), принудительно подключает `ansible.cfg` и перед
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

Плейбук `site.yml` последовательно выполняет: подготовку ОС (`prereq`), установку
k3s server и agents, Calico, ingress-nginx, local-path и smoke-тест кластера.

Замечания:

- Пользователь `deploy`, создаваемый Terraform, имеет passwordless sudo, поэтому
  на запрос `BECOME password:` достаточно нажать Enter.
- В неинтерактивных сценариях (CI) используйте `-i` вместо `-it` и направьте
  stdin в `/dev/null`:

  ```bash
  docker run --rm -i \
    -w "$(pwd)" \
    -v "$(pwd)":"$(pwd)" \
    -v "$HOME/.ssh/":"$HOME/.ssh/" \
    -e ANSIBLE_CONFIG="$(pwd)/ansible.cfg" \
    willhallonline/ansible:2.20-alpine-3.24 \
    sh -c "pip install --break-system-packages --quiet netaddr && ansible-playbook playbooks/site.yml -i inventory/generated.yml" < /dev/null
  ```

- `--break-system-packages` нужен из-за PEP 668 в образе; `netaddr` — небольшой
  pure-Python пакет и ставится за секунды.
- `-v "$HOME/.ssh/":"$HOME/.ssh/"` пробрасывает ключи по абсолютному пути —
  именно его `inventory/generated.yml` хранит в `ansible_ssh_private_key_file`.
- `ANSIBLE_CONFIG` задан явно: смонтированный каталог считается world-writable,
  и без этого Ansible проигнорировал бы `ansible.cfg`.

Альтернатива длинной команде — скрипт `scripts/ansible-docker.sh`. Коллекции и
`netaddr` ставятся в репозиторий один раз (`.ansible-deps` переживает запуски):

```bash
scripts/ansible-docker.sh ansible-galaxy collection install -r collections/requirements.yml
scripts/ansible-docker.sh python3 -m pip install \
  --target=/workspace/.ansible-deps --break-system-packages -q netaddr

scripts/ansible-docker.sh ansible-playbook playbooks/site.yml -i inventory/generated.yml --ask-become-pass
scripts/ansible-docker.sh ansible-playbook playbooks/smoke.yml -i inventory/generated.yml --ask-become-pass
```

Проверка кластера (smoke-тест) включена в `site.yml`; отдельно её можно запустить
плейбуком `smoke.yml` (часть команд выше — третья строка).

## Шаг 3. Запуск плейбука получения kubeconfig в Docker

В образе `willhallonline/ansible` нет `kubectl`, а роль `k3s_server` доставляет
kubeconfig только если на control node установлен `kubectl`. Поэтому получение
kubeconfig выполняется специальным запуском:

- контейнер запускается от root (`-u 0`) — kubectl ставится через `apk`
  (musl-сборка для Alpine; официальный бинарник под glibc на Alpine не работает);
- каталог `~/.kube` смонтирован в `~/.kube` хоста → `/root/.kube` при `-u 0`,
  поэтому результат оказывается на хосте;
- тег `kubeconfig` ограничивает выполнение блоком доставки в роли `k3s_server`;
- `-e api_endpoint=<публичный IP cp1>` подставляет публичный адрес в `server:`
  kubeconfig (по умолчанию в инвентаре — приватный `10.0.0.x`, недоступный с
  хоста; публичный IP добавлен в `tls-san` ВМ, поэтому сертификат k3s его
  принимает);
- `chown` в конце возвращает владельца файлов пользователю хоста (иначе файлы
  `0600` от root будут недоступны).

```bash
# публичный IP сервера cp1 — извлекается из сгенерированного инвентаря (см. выше)
export CP1_IP=$(grep -A4 '"cp1"' inventory/generated.yml \
  | grep '"ansible_host"' | sed -E 's/.*"ansible_host": "([^"]+)".*/\1/')

docker run --rm -it -u 0 \
  -w "$(pwd)" \
  -v "$(pwd)":"$(pwd)" \
  -v "$HOME/.ssh/":"$HOME/.ssh/" \
  -v "$HOME/.kube":/root/.kube \
  -e ANSIBLE_CONFIG="$(pwd)/ansible.cfg" \
  willhallonline/ansible:2.20-alpine-3.24 \
  sh -c "apk add --no-cache kubectl >/dev/null && pip install --break-system-packages --quiet netaddr && \
    ansible-playbook playbooks/site.yml -i inventory/generated.yml --tags kubeconfig \
    -e fetch_kubeconfig=true -e api_endpoint=$CP1_IP && \
    chown -R 1000:1000 /root/.kube"
```

`$CP1_IP` подставляется хостовым шеллом перед запуском контейнера: `sh -c "... -e api_endpoint=$CP1_IP ..."` разворачивается в фактический IP, например `51.250.72.80`. Если он не определился (пустая строка), проверьте, что в `inventory/generated.yml` есть блок `cp1` с ключом `ansible_host`.

После завершения kubeconfig доступен на хосте обычному `kubectl` (контекст
`k3s-ansible`):

```bash
kubectl --context k3s-ansible get nodes
```

Когда шаг нужен:

- всегда при новом развёртывании через Docker (обычный deploy на шаге 2 тихо
  пропускает fetch, так как в контейнере нет `kubectl`);
- для переподключения к пересозданной инфраструктуре;
- переменная `fetch_kubeconfig` по умолчанию равна `true` (см. `inventory/sample.yml`),
  поэтому `-e fetch_kubeconfig=true` в команде — для явности; при `fetch_kubeconfig=false`
  доставка будет пропущена.

## Шаг 4. Запуск плейбука установки ArgoCD в Docker

Установка ArgoCD выполняется отдельным плейбуком после того, как кластер k3s
поднят (шаг 2) и к нему есть доступ:

```bash
docker run --rm -it \
  -w "$(pwd)" \
  -v "$(pwd)":"$(pwd)" \
  -v "$HOME/.ssh/":"$HOME/.ssh/" \
  -e ANSIBLE_CONFIG="$(pwd)/ansible.cfg" \
  willhallonline/ansible:2.20-alpine-3.24 \
  sh -c "pip install --break-system-packages --quiet netaddr && ansible-playbook playbooks/argocd.yml -i inventory/generated.yml"
```

Предусловия:

- **`argocd_admin_password`**: плейбук падает, если пароль пуст. Задайте его в
  `terraform/terraform.tfvars` до `terraform apply` (тогда он попадёт в
  `inventory/generated.yml`) либо передайте прямо при запуске:

  ```bash
  ... sh -c "pip install --break-system-packages --quiet netaddr && \
    ansible-playbook playbooks/argocd.yml -i inventory/generated.yml \
    -e argocd_admin_password='ваш-пароль'"
  ```

- **Репозиторий демо-приложения**: `argocd_repo_url` по умолчанию указывает на
  публичный репозиторий `https://github.com/kmor76/k8s-setup.git`, доступ по
  HTTPS без кредов. Менять ничего не нужно.
- **Порт NodePort `30090`** открыт: security group открывает его автоматически
  (из значений `inventory/sample.yml`).

Что делает плейбук:

- применяет вендоренный манифест ArgoCD **v3.6.1**;
- переводит сервис `argocd-server` в NodePort и включает `server.insecure` (UI по
  HTTP, без TLS-редиректа);
- задаёт пароль администратора (bcrypt-хеш в Secret `argocd-secret`);
- создаёт демо-Application `demo`, который разворачивает `argocd/apps/demo`
  (nginx) из публичного GitHub-репозитория `argocd_repo_url`;
- ждёт статуса Application `Synced/Healthy`.

Тот же запуск — скриптом:

```bash
scripts/ansible-docker.sh ansible-playbook playbooks/argocd.yml -i inventory/generated.yml
```

Проверка результата:

```bash
# UI — логин admin, пароль из argocd_admin_password
# http://<любой-node-ip>:30090

kubectl --context k3s-ansible -n argocd get app demo
#           SYNC STATUS   HEALTH STATUS
# demo      Synced        Healthy
```

> Если демо-приложение ещё не в ветке по умолчанию репозитория
> `argocd_repo_url`, укажите целевую ревизию:
> `-e argocd_app_target_revision=<ветка-or-коммит>`. По умолчанию используется
> `HEAD` ветки по умолчанию.

## Полный цикл по шагам и сворачивание

Все шаги выполняются последовательно, каждый ждёт завершения предыдущего:

```bash
scripts/tf-docker.sh -chdir=terraform apply                                 # шаг 1
scripts/ansible-docker.sh ansible-playbook playbooks/site.yml \
  -i inventory/generated.yml --ask-become-pass                             # шаг 2
# шаг 3 — команда из раздела «Получение kubeconfig» (нужен публичный IP)
scripts/ansible-docker.sh ansible-playbook playbooks/argocd.yml \
  -i inventory/generated.yml                                               # шаг 4
```

Сворачивание инфраструктуры — из Docker, тем же способом, что и apply:

```bash
# через shell-функцию tf() из шага 1 или напрямую:
tf -chdir=terraform destroy -auto-approve
# либо
scripts/tf-docker.sh -chdir=terraform destroy -auto-approve
```

Это удалит все 7 ресурсов (3 ВМ, VPC, subnet, security group; `inventory/generated.yml`
останется на диске — удалите его при необходимости вручную).

## Управление ВМ через `yc` (без Docker)

Проверять состояние ВМ и временно останавливать/запускать их удобнее CLI
`yc` (не Terraform). Terraform не имеет желаемого состояния «остановлена» для
`yandex_compute_instance` (управляет только наличием, не power-статусом), поэтому
остановка/запуск выполняется через `yc`, а Terraform продолжает управлять
ресурсами как прежде — остановленная ВМ не считается «дрейфом» и не
перезапускается сама по себе.

Имена узлов задаются в `terraform.tfvars` (`cluster_name` + `cp1`, `w1`, `w2`), по
умолчанию — `k3s-cp1`, `k3s-w1`, `k3s-w2`.

```bash
# список ВМ и их статус/публичный IP
yc compute instance list

# остановить узел (данные и диски сохраняются; плата только за диски)
yc compute instance stop k3s-cp1

# запустить снова
yc compute instance start k3s-cp1

# перезапустить
yc compute instance restart k3s-cp1

# посмотреть статус одной ВМ
yc compute instance get k3s-cp1 | grep -E 'status|name|zone_id'
```

Замечания:

- Адрес узла можно перепроверить через `yc compute instance list`; при статическом
  IP (`use_static_public_ips = true`, по умолчанию) он не меняется после рестарта.
- Останавливать/запускать ВМ можно через `yc` в любом порядке — Terraform не будет
  тянуть их обратно сам. Но **не запускайте** узлы/не применяйте `terraform apply`
  параллельно с остановкой: это может привести к частично изменённому кластеру.
- Это действие не является частью «Docker-цикла» из этой документации — `yc` CLI,
  как и для генерации токена в шаге 1, должен быть установлен на хосте.
- После остановки/запуска k3s-кластер может терять редкие лидеров/повторно
  стабилизироваться; для кратковременной остановки worker-узлов это допустимо.

## Сводка: образы и обёртки

| Инструмент | Образ | Скрипт |
|---|---|---|
| Terraform | `hashicorp/terraform:1.9.8` | `scripts/tf-docker.sh` |
| Ansible | `willhallonline/ansible:2.20-alpine-3.24` | `scripts/ansible-docker.sh` |

Подробности конфигурации Terraform — в [`terraform_readme.md`](terraform_readme.md),
полное описание плейбуков и ролей — в [`README.md`](../../README.md).
