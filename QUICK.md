0. Создать SSH ключ

Генерация, где используется

1. YC токен

Ссылка на документацию по YC cli, описание процесса 

yc init

export YC_TOKEN="$(yc iam create-token)"
export YC_CLOUD_ID="$(yc config get cloud-id)"
export YC_FOLDER_ID="$(yc config get folder-id)"

2. Терраформ apply

При первом запуске: 
скопировать terraform/.terraformrc.example в $HOME/.terraformrc
и запустить init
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
  
3. K3S setup

Описание что ставиться: calico, тест helm итд

docker run --rm -it \
  -w "$(pwd)" \
  -v "$(pwd)":"$(pwd)" \
  -v "$HOME/.ssh/":"$HOME/.ssh/" \
  -e ANSIBLE_CONFIG="$(pwd)/ansible.cfg" \
  willhallonline/ansible:latest \
  sh -c "pip install --break-system-packages --quiet netaddr && ansible-playbook playbooks/site.yml -i inventory/generated.yml"
  

4. Получение Kubeconfig

В плейбуке установки есть получение kubeconfig. Есть отдельный tag для получения

# публичный IP сервера cp1 — извлекается из сгенерированного инвентаря
export CP1_IP=$(grep -A4 '"cp1"' inventory/generated.yml \
  | grep '"ansible_host"' | sed -E 's/.*"ansible_host": "([^"]+)".*/\1/')

docker run --rm -it -u 0 \
  -w "$(pwd)" \
  -v "$(pwd)":"$(pwd)" \
  -v "$HOME/.ssh/":"$HOME/.ssh/" \
  -v "$HOME/.kube":/root/.kube \
  -e ANSIBLE_CONFIG="$(pwd)/ansible.cfg" \
  willhallonline/ansible:latest \
  sh -c "apk add --no-cache kubectl >/dev/null && pip install --break-system-packages --quiet netaddr && \
    ansible-playbook playbooks/site.yml -i inventory/generated.yml --tags kubeconfig \
    -e fetch_kubeconfig=true -e api_endpoint=$CP1_IP && \
    chown -R 1000:1000 /root/.kube"
	
cp -r $HOME/.kube /mnt/c/
	

5. Установка ArgoCD

Как проверить, где пароль.

docker run --rm -it \
  -w "$(pwd)" \
  -v "$(pwd)":"$(pwd)" \
  -v "$HOME/.ssh/":"$HOME/.ssh/" \
  -e ANSIBLE_CONFIG="$(pwd)/ansible.cfg" \
  willhallonline/ansible:latest \
  sh -c "pip install --break-system-packages --quiet netaddr && ansible-playbook playbooks/argocd.yml -i inventory/generated.yml"