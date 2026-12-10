### Установка WSL

1. В PowerShell от имени администратора выполните `wsl --install`, должен установиться Ubuntu, перезагрузите ПК.
2. В Docker Desktop перейдите в `Settings` ➜ раздел `Resources` ➜ `WSL integration`. Поставьте галочку на пункте `Enable integration with my default WSL distro` и переключите ползунок в активное положение на Ubuntu.
3. В новом окне Power Shell список доступных систем можно узнать командой `wsl -l`. Запустите Ubuntu следующей командой `wsl -s Ubuntu`.
<a id="ssh-key-generate"></a>
4. Ansible подключается к нодам по SSH по ключу. Если пары ключей ещё нет - сгенерируйте её (на control node, т.е. в WSL/Linux):
```bash
ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519 -N ""
cat ~/.ssh/id_ed25519.pub
```
 Дальше ключ нужно **прописать в конфигурации**:
- Вариант А **(Terraform)**: в [`terraform/terraform.tfvars.example`](/terraform/terraform.tfvars.example) (до выполнения всех команд) указываются пути
к ключам.
```hcl
  ssh_user             = "deploy"
  ssh_public_key_path  = "~/.ssh/id_ed25519.pub"
  ssh_private_key_path = "~/.ssh/id_ed25519"
```
**Важно про `~`:** он разворачивается относительно того, **кто и где**
запускает Terraform. Запускаете в WSL - `~` = `/home/<user>` (правильно,
и для хоста, и для Ansible-контейнера). Запускаете в PowerShell - получите
путь Windows, который в контейнере невалиден.
Ключ должен лежать в `~/.ssh` WSL с правами `chmod 600` - не на `/mnt/c/...`.

- Вариант Б **(Свои сервера)**: добавьте публичный ключ в `~/.ssh/authorized_keys`
нужного пользователя на каждой ноде.

5. Можно выполнять командны из [`README.md`](/README.md#инфраструктура-в-yandex-cloud-terraform)
