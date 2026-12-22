# Quick Start: установка кластера k3s в Yandex Cloud

Пошаговая инструкция по развёртыванию кластера с нуля: от создания
инфраструктуры в Yandex Cloud через Terraform до установки k3s, получения
kubeconfig и доступа к ArgoCD.

Все команды выполняются из корня репозитория (`k8s-setup`). Terraform и
Ansible запускаются в Docker-контейнерах, поэтому на хосте достаточно Docker и
Yandex Cloud CLI (`yc`).

## Предусловия

- Docker;
- файл `~/.terraformrc` с зеркалом провайдера (см.
  `terraform/.terraformrc.example`);
- заполненный `terraform/terraform.tfvars`: скопируйте
  `terraform/terraform.tfvars.example` и поправьте параметры под себя, включая
  `argocd_admin_password`;
- открытые порты для API и NodePort (по умолчанию security group открывает их,
  см. `terraform/terraform.tfvars`).

> Пункты 1, 2 и `terraform init` в пункте 4 выполняются **только один раз**
> (при первой настройке машины/репозитория).

## 1. Установка Yandex Cloud CLI (`yc`) — один раз

Зачем: `yc` нужен для аутентификации и получения токена, cloud-id и folder-id.

```bash
curl -sSL https://storage.yandexcloud.net/yandexcloud-yc/install.sh | bash
```

Установщик кладёт бинарник в `~/yandex-cloud/bin`. Чтобы команда была доступна,
перезапустите терминал или добавьте каталог в `PATH`:

```bash
export PATH="$HOME/yandex-cloud/bin:$PATH"
```

Затем авторизуйтесь в нужном облаке и каталоге (интерактивно):

```bash
yc init
```

Проверка:

```bash
yc config list
```

Ожидаемый результат: выводятся `cloud-id`, `folder-id` и выбранная зона
(`zone`), соответствующие вашему облаку и каталогу.

## 2. Генерация SSH-ключа — один раз

Зачем: Terraform прописывает публичный ключ в создаваемые ВМ, а Ansible
ходит на них по приватному ключу.

```bash
mkdir -p ~/.ssh && chmod 700 ~/.ssh
ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519 -N ""
```

Проверка:

```bash
ls -l ~/.ssh/id_ed25519 ~/.ssh/id_ed25519.pub
```

Ожидаемый результат: оба файла существуют, приватный ключ имеет права `600`.
Если ключ уже есть, повторно генерировать его не нужно (пути к ключу задаются
в `terraform/terraform.tfvars`: `ssh_public_key_path`,
`ssh_private_key_path`).

## 3. Переменные окружения Yandex Cloud

Зачем: Terraform-провайдер и контейнеры используют токен и идентификаторы
облака/каталога из переменных окружения. Выполняется в каждой новой сессии
(токен `YC_TOKEN` живёт ограниченное время).

```bash
export YC_TOKEN="$(yc iam create-token)"
export YC_CLOUD_ID="$(yc config get cloud-id)"
export YC_FOLDER_ID="$(yc config get folder-id)"
```

Проверка:

```bash
echo "${YC_TOKEN:+YC_TOKEN set} cloud=$YC_CLOUD_ID folder=$YC_FOLDER_ID"
```

Ожидаемый результат: `YC_TOKEN set cloud=<cloud-id> folder=<folder-id>`.

> Примечание: в `docker run` также пробрасывается `YC_ZONE` (если вы её
> используете). При длительной установке обновите токен повторным `export`.

## 4. Создание инфраструктуры (Terraform)

### 4.1. `terraform init` — один раз

Зачем: инициализировать рабочий каталог Terraform и скачать провайдер
`yandex-cloud/yandex`.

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
  -chdir=terraform init
```

Ожидаемый результат: `Terraform has been successfully initialized!`. Повторять
`init` нужно только при изменении версии провайдера или конфигурации бэкенда.

### 4.2. Создание ВМ и сети

Зачем: создать сеть, security group, ВМ (`cp1` и worker-узлы) и
сгенерировать `inventory/generated.yml` для Ansible.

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
  -chdir=terraform apply
```

Проверка: Terraform сообщает об успешном применении, а в
`inventory/generated.yml` появились хосты.

```bash
grep -E 'ansible_host|\[server\]|\[agents\]' inventory/generated.yml
```

Ожидаемый результат: в инвентаре есть сервер `cp1` и нужное число агентов с
их `ansible_host`.

## 5. Установка кластера k3s

Зачем: настроить узлы, установить k3s (server + agents), Calico,
ingress-nginx, local-path и прогнать smoke-тесты.

```bash
docker run --rm -it \
  -w "$(pwd)" \
  -v "$(pwd)":"$(pwd)" \
  -v "$HOME/.ssh/":"$HOME/.ssh/" \
  -e ANSIBLE_CONFIG="$(pwd)/ansible.cfg" \
  willhallonline/ansible:2.20-alpine-3.24 \
  sh -c "pip install --break-system-packages --quiet netaddr && ansible-playbook playbooks/site.yml -i inventory/generated.yml"
```

Если Ansible запросит `BECOME password:` — пользователь `deploy` создан с
passwordless sudo, достаточно нажать Enter.

Проверка: плейбук завершился без ошибок; в конце выполняются smoke-тесты
(узлы, системные поды, PVC, приложение через Ingress).

Ожидаемый результат: `PLAY RECAP` с `failed=0` для всех хостов.

## 6. Kubeconfig на control node

Зачем: получить kubeconfig из контейнера на хостовую машину, чтобы работать с
кластером через локальный `kubectl`. Адрес API подставляется публичным IP
`cp1`.

Сначала извлеките IP сервера из инвентаря:

```bash
export CP1_IP=$(grep -A4 '"cp1"' inventory/generated.yml \
  | grep '"ansible_host"' | sed -E 's/.*"ansible_host": "([^"]+)".*/\1/')
```

Затем перезапустите `site.yml` только с тегом `kubeconfig`:

```bash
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

Проверка: локальный `kubectl` видит узлы кластера.

```bash
kubectl get nodes
```

Ожидаемый результат: все узлы (`cp1` и агенты) в статусе `Ready`.

## 7. Установка ArgoCD

Зачем: развернуть ArgoCD с UI по HTTP на NodePort `30090` и задать пароль
администратора.

```bash
docker run --rm -it \
  -w "$(pwd)" \
  -v "$(pwd)":"$(pwd)" \
  -v "$HOME/.ssh/":"$HOME/.ssh/" \
  -e ANSIBLE_CONFIG="$(pwd)/ansible.cfg" \
  willhallonline/ansible:2.20-alpine-3.24 \
  sh -c "pip install --break-system-packages --quiet netaddr && ansible-playbook playbooks/argocd.yml -i inventory/generated.yml -e argocd_admin_password='<ваш-пароль>'"
```

Проверка: сервис ArgoCD отвечает на публичном IP сервера.

```bash
curl -v "http://$CP1_IP:30090"
```

Ожидаемый результат: HTTP-ответ ArgoCD (страница/редирект UI).

Доступ к UI: `http://$CP1_IP:30090`, логин `admin`, пароль — тот, что вы
передали в `argocd_admin_password`.

## Итог

После выполнения шагов:

- в Yandex Cloud созданы ВМ кластера;
- k3s-кластер установлен и проверен smoke-тестами;
- `kubectl` на control node настроен на кластер;
- ArgoCD доступен по адресу `http://<IP-сервера>:30090`.
