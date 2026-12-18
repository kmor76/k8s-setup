# Часто задаваемые вопросы и проблемы

### Содержание
- [Важные замечания](#важные-замечания)
- [Общие проблемы](#общие-проблемы)
- [Падение подключения при выполнении Terraform скриптов](#падение-подключения-при-выполнении-terraform-скриптов)
- [Доставка kubeconfig из контейнера на хостовую машину](#доставка-kubeconfig-из-контейнера-на-хостовую-машину)
- [Несколько сетевых интерфейсов](#несколько-сетевых-интерфейсов)
- [Установка ArgoCD](#установка-argocd)
- [Установка K8s](#установка-k8s)
- [Запуск Terraform из Docker](#запуск-terraform-из-docker)

## Важные замечания
- Скрипт `scripts/ansible-docker.sh` не ставит `netaddr` автоматически —
  доустановите его в `./.ansible-deps`:

  ```sh
  scripts/ansible-docker.sh python3 -m pip install \
    --target=/workspace/.ansible-deps --break-system-packages -q netaddr
  ```

  Либо выполните установку прямо в контейнере перед плейбуком:

  ```sh
  docker run --rm -it \
    -w "$(pwd)" \
    -v "$(pwd)":"$(pwd)" \
    -v "$HOME/.ssh/":"$HOME/.ssh/" \
    -e ANSIBLE_CONFIG="$(pwd)/ansible.cfg" \
    willhallonline/ansible:2.20-alpine-3.24 \
    sh -c "pip install --break-system-packages --quiet netaddr && ansible-playbook playbooks/site.yml -i inventory/generated.yml"
  ```
- Пользователь `deploy`, создаваемый Terraform, имеет passwordless sudo, поэтому
  на запрос `BECOME password:` достаточно нажать Enter. В неинтерактивных
  сценариях (CI) используйте `-i` вместо `-it` и направьте stdin в `/dev/null`.
- `--break-system-packages` нужен из-за PEP 668 в образе; `netaddr` — небольшой
  pure-Python пакет и ставится за секунды.
- `-v "$HOME/.ssh/":"$HOME/.ssh/"` пробрасывает ключи по абсолютному пути —
  именно его `inventory/generated.yml` хранит в `ansible_ssh_private_key_file`.
- `ANSIBLE_CONFIG` задан явно: смонтированный каталог считается world-writable,
  и без этого Ansible проигнорировал бы `ansible.cfg`.
- Тот же запуск доступен как скрипт `scripts/ansible-docker.sh`:

  ```bash
  scripts/ansible-docker.sh ansible-galaxy collection install -r collections/requirements.yml
  scripts/ansible-docker.sh python3 -m pip install \
    --target=/workspace/.ansible-deps --break-system-packages -q netaddr
  scripts/ansible-docker.sh ansible-playbook playbooks/site.yml -i inventory/generated.yml --ask-become-pass
  scripts/ansible-docker.sh ansible-playbook playbooks/smoke.yml -i inventory/generated.yml --ask-become-pass
  ```

Если инфраструктура уже существует, используйте свой инвентарь, как описано
ниже.


## Общие проблемы
- **`kubectl` не видит кластер на server.** Убедитесь, что команда запускается
  от пользователя из `ansible_user` (роль создаёт `~/.kube/config`), либо
  используйте `sudo k3s kubectl`.
- **Calico IP pool не совпадает с CIDR.** После первого создания пула CIDR
  менять нельзя. Проверьте, что `cluster-cidr` и `calico_ipv4pool_cidr`
  совпадают, и при необходимости переустановите кластер через `reset.yml`.
- **Узлы `NotReady`.** Проверьте `kubectl -n kube-system get pods -l k8s-app=calico-node`
  и логи `calico-node`; чаще всего это firewall (UDP `4789`) или неверный
  `calico_ip_autodetection_method`.
- **Ingress не отвечает.** Проверьте `kubectl -n ingress-nginx get svc` (должны
  быть NodePort `30080`/`30443`) и что на узле открыты эти порты.
- **Узел без интернета.** k3s и образы Calico скачиваются при установке. Если
  worker подключён только к локальной сети, включите NAT на узле с интернетом
  (например, `iptables -t nat -A POSTROUTING -s 10.0.0.0/24 -o <uplink> -j MASQUERADE`
  и маршрут по умолчанию на worker через этот узел) либо используйте airgap:
  заранее скачайте `k3s`, `k3s-install.sh` и `k3s-airgap-images-<arch>.tar.zst`,
  а также импортируйте образы Calico через `k3s ctr images import`.
- **PVC не привязывается.** local-path создаёт PV только на узле, где
  запланирован под; проверьте events PVC и наличие места.
- **Повторный запуск показывает `changed`.** Установочные задачи vendor-роли
  k3s всегда помечаются изменёнными; это ожидаемо и не означает дрейф
  конфигурации.
- **`terraform init` не может найти провайдер.** Проверьте сетевой доступ к
  реестру Terraform и версию провайдера в `versions.tf`.
- **`Недопустимый индекс` для `yandex_vpc_address`.** Убедитесь, что
  параметр `use_static_public_ips` согласован между этапами планирования и применения.
- **`inventory/generated.yml` остаётся `root:root 644`.** `local_file` не
  меняет права существующего файла, а режим из `file_permission` при создании
  обрезается umask контейнера. Права выставляет ресурс
  `terraform_data.inventory_permissions` явным `chmod` при создании и при
  каждом изменении инвентаря. Если права сброшены вручную, повторите chmod:
  `scripts/tf-docker.sh -chdir=terraform apply -replace=terraform_data.inventory_permissions`
  (или `sudo chmod 666 inventory/generated.yml`).
- **Ansible не может подключиться.** Проверьте `scripts/tf-docker.sh -chdir=terraform output nodes`, правила для групп безопасности и соответствие `ssh_user` ключу, установленному на виртуальных машинах.
- **`kubectl` работает только внутри VPC.** В сгенерированном инвентарном списке в качестве `api_endpoint` используется частный IP-адрес. Используйте публичный IP-адрес с соответствующим
  `tls-san` или подключитесь через SSH-туннель.

## Падение подключения при выполнении Terraform скриптов

Добавьте файл конфигурации CLI Terraform со следующим содержимым:

- **Windows**: `terraform.rc` в `%APPDATA%`
  (`C:\Users\<пользователь>\AppData\Roaming\terraform.rc`);
- **Linux/macOS**: `$HOME/.terraformrc`.

```txt
provider_installation {
  network_mirror {
    url = "https://terraform-mirror.yandexcloud.net/"
    include = ["registry.terraform.io/*/*"]
  }
  direct {
    exclude = ["registry.terraform.io/*/*"]
  }
}
```
```sh
cp /mnt/c/Users/$USER/AppData/Roaming/terraform.rc ~/.terraformrc && sed -i 's/\r$//' ~/.terraformrc

```
Важно, чтобы при выполнении, у вас были отключены программы изменяющие сетевые пакеты, так как это тоже влияет на стабильность.

## Доставка kubeconfig из контейнера на хостовую машину

По умолчанию kubeconfig забирается на control node (`fetch_kubeconfig: true` в
инвентаре): роль скачивает `/etc/rancher/k3s/k3s.yaml` и сохраняет его в
`~/.kube/config` **на хосте** (каталог `~/.kube` смонтирован в контейнер).
Если kubeconfig по какой-то причине не был доставлен, его можно получить
отдельным запуском с тегом `kubeconfig`:

```bash
# публичный IP сервера cp1 — извлекается из сгенерированного инвентаря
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

cp -r $HOME/.kube /mnt/c/
```

Замечания к этой команде:

- Контейнер запускается от root (`-u 0`): kubectl ставится через `apk`
  (musl-сборка для Alpine). Скачивать официальный бинарник kubectl не стоит —
  он собран под glibc и на Alpine не выполняется.
- Роль выполняет задачи «kubeconfig» на control node (контейнер) и пишет
  `~/.kube/config.new`, затем объединяет его в `~/.kube/config`. Каталог
  `~/.kube` смонтирован в `/root/.kube` (HOME=/root при `-u 0`), поэтому оба
  файла оказываются на хосте.
- `chown -R 1000:1000 /root/.kube` в конце возвращает владельца файлов
  пользователю хоста — без этого они останутся от root (0600) и будут
  недоступны.
- `-e api_endpoint=<публичный IP cp1>` подставляет публичный адрес в
  `server:` kubeconfig: по умолчанию в инвентаре записан приватный IP
  (`10.0.0.x`), недоступный с хоста. Сертификат k3s включает публичный IP
  (он добавлен в `tls-san` при создании ВМ).
- Тег `kubeconfig` вынесен на блок fetch в роли `k3s_server` — без этой
  правки `--tags kubeconfig` не выполнял копирование.
- Полученный `~/.kube/config` используется обычным `kubectl` на хосте
  (контекст `k3s-ansible`):

  ```bash
  kubectl --context k3s-ansible get nodes
  ```

## Несколько сетевых интерфейсов

Если у узла несколько интерфейсов (например, Ethernet + Wi-Fi), k3s по умолчанию
может выбрать адрес default-route, а не тот, по которому к нему подключается
Ansible. В инвентаре это уже учтено:

```yaml
    server_config_yaml: |
      node-ip: "{{ ansible_host }}"
    agent_config_yaml: |
      node-ip: "{{ ansible_host }}"
```

`ansible_host` должен быть адресом, доступным с остальных узлов кластера.

## Установка ArgoCD

```sh
docker run --rm -it \
  -w "$(pwd)" \
  -v "$(pwd)":"$(pwd)" \
  -v "$HOME/.ssh/":"$HOME/.ssh/" \
  -e ANSIBLE_CONFIG="$(pwd)/ansible.cfg" \
  willhallonline/ansible:2.20-alpine-3.24 \
  sh -c "pip install --break-system-packages --quiet netaddr && ansible-playbook playbooks/argocd.yml -i inventory/generated.yml"
```

## Установка K8s
Ставиться: calico, тест helm и т.д.

```sh
docker run --rm -it \
  -w "$(pwd)" \
  -v "$(pwd)":"$(pwd)" \
  -v "$HOME/.ssh/":"$HOME/.ssh/" \
  -e ANSIBLE_CONFIG="$(pwd)/ansible.cfg" \
  willhallonline/ansible:2.20-alpine-3.24 \
  sh -c "pip install --break-system-packages --quiet netaddr && ansible-playbook playbooks/site.yml -i inventory/generated.yml"
```

## Запуск Terraform из Docker
При первом запуске: 
скопировать `terraform/.terraformrc.example` в `$HOME/.terraformrc`
и запустить `init`
```sh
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

```sh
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