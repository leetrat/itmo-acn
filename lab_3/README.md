# Отчет по лабораторной работе №3 по курсу «Администрирование компьютерных сетей»

**Выполнили:**
- Ремнева Алиса (K3360)
- Кармазин Арсений (K3361)
- Маслов Иван (K3362)
- Новицкая Елизавета (K3362)
- Толкачев Тимур (K3361)

\
**Выбранный вариант задания:** **2.b** - вся работа выполняется на удалённом сервере `yippe.hs.vc` (IP `31.77.146.182`), а не на локальной машине.

---

## Цель работы

На целевом сервере развернуть Ansible и веб-сервер Caddy, автоматизировав установку и конфигурирование через playbook и шаблон Jinja2 с переменными.

---

## Часть 1. Установка и настройка Ansible

### 1.1. Подготовка окружения и установка Ansible

Ansible поставлен в изолированное виртуальное окружение `.venv` (в системный Python пакеты не ставил, чтобы не ломать дистрибутив и не получать конфликтов версий):

```
$ source .venv/bin/activate.fish
$ pip install ansible
```

Установился `ansible-core 2.21`, интерпретатор - `python3.14` из venv.

![ansible_install_1.png](assets/ansible_install_1.png)

![ansible_install_2.png](assets/ansible_install_2.png)

### 1.2. Конфигурация: `ansible.cfg` и `inventory/hosts`

Рабочая директория - `~/AdmCompNet-II`. В ней созданы базовый конфиг и папка инвентаря:

```
$ mkdir inventory
$ micro ansible.cfg
$ cat ansible.cfg

[defaults]
host_key_checking     = false
inventory             = inventory/hosts
```

Файл `inventory/hosts`:

```ini
[my_servers]
local_server      ansible_host=localhost
```

`host_key_checking = false` - чтобы Ansible не спрашивал подтверждение отпечатка ключа при первом SSH-подключении; `inventory = inventory/hosts` - чтобы рабочая директория и путь к инвентарю были едиными для всех команд и playbook'ов.

### 1.3. Проверка связи с «клиентом»

```
$ ansible my_servers -m ping -c local
$ ansible my_servers -m setup -c local
```

Ключ `-c local` обязателен для локальных хостов - без него Ansible по умолчанию пытается подключиться по SSH.

![ansible_servers_ping_local.png](assets/ansible_servers_ping_local.png)

Модуль `setup` вернул полный набор фактов об узле (IP-адреса, архитектура, параметры BIOS и т.д.), значит SSH/local-транспорт работает корректно:

![ansible_servers_setup_local.png](assets/ansible_servers_setup_local.png)

### 1.4. Ad-hoc команды: создание, проверка и удаление файла

Создание файла с произвольным содержимым через модуль `shell`:

```
$ ansible my_servers -c local -m shell -a 'echo test_file_content > $HOME/AdmCompNet-II/test.txt'
local_server | CHANGED | rc=0
```

Проверка, что файл создан с нужным именем и содержимым:

![ansible_ad_hoc_file_creation_local.png](assets/ansible_ad_hoc_file_creation_local.png)

![ansible_ad_hoc_file_creation_local_test.png](assets/ansible_ad_hoc_file_creation_local_test.png)

```
$ cat test.txt
test_file_content
```

Удаление файла через модуль `file`:

```
$ ansible my_servers -c local -m file -a 'path=$HOME/AdmCompNet-II/test.txt state=absent'
```

---

## Часть 2. Установка Caddy через playbook

### 2.1. Инициализация роли

В рабочей директории создана папка `roles`, в ней инициализировано «дерево» роли:

```
$ ansible-galaxy init caddy_deploy
- Role caddy_deploy was created successfully
```

Структура роли:

![ansible_caddy_deploy_tree.png](assets/ansible_caddy_deploy_tree.png)

```
roles/
└── caddy_deploy/
    ├── defaults/main.yml
    ├── files/
    ├── handlers/main.yml
    ├── meta/main.yml
    ├── README.md
    ├── tasks/main.yml
    ├── templates/
    ├── tests/
    └── vars/main.yml
```

### 2.2. Описание шагов в `roles/caddy_deploy/tasks/main.yml`

Задачи в роли - это, по сути, несколько `ansible -m *` подряд:

![ansible_caddy_deploy_main_task.png](assets/ansible_caddy_deploy_main_task.png)

```yaml
---
# tasks file for caddy_deploy

- name: Install prerequisites
  apt:
    pkg:
      - debian-keyring
      - debian-archive-keyring
      - apt-transport-https
      - curl

- name: Add key for Caddy repo
  apt_key:
    url: https://dl.cloudsmith.io/public/caddy/stable/gpg.key
    state: present
    keyring: /usr/share/keyrings/caddy-stable-archive-keyring.gpg

- name: add Caddy repo
  apt_repository:
    repo: "deb [signed-by=/usr/share/keyrings/caddy-stable-archive-keyring.gpg] https://dl.cloudsmith.io/public/caddy/stable/deb/debian any-version main"
    state: present
    filename: caddy-stable

- name: add Caddy src repo
  apt_repository:
    repo: "deb-src [signed-by=/usr/share/keyrings/caddy-stable-archive-keyring.gpg] https://dl.cloudsmith.io/public/caddy/stable/deb/debian any-version main"
    state: present
    filename: caddy-stable

- name: Install Caddy webserver
  apt:
    name: caddy
    update_cache: yes
    state: present
```

### 2.3. Отличие от кода из ТЗ (обход deprecated-модулей)

При запуске на `ansible-core 2.21` модуль `apt_key` и `apt_repository` выдают предупреждение о deprecated (а `apt_key` в новых версиях вообще убран в пользу `deb822_repository`). Поэтому шаги «Add key» и «add Caddy repo» переписаны на актуальную схему из
[официальной инструкции Caddy для Debian/Ubuntu](https://caddyserver.com/docs/install#debian-ubuntu-raspbian): ключ скачивается модулем `get_url` в ASCII-формате, а затем «раскодируется» через `gpg --dearmor`:

![ansible_caddy_deploy_with_domain_fix.png](assets/ansible_caddy_deploy_with_domain_fix.png)

```yaml
- name: Download Caddy repo signing key (armored)
  get_url:
    url: https://dl.cloudsmith.io/public/caddy/stable/gpg.key
    dest: /usr/share/keyrings/caddy-stable-archive-keyring.asc
    mode: "0644"

- name: Dearmor Caddy repo signing key
  command:
    cmd: gpg --dearmor --yes -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg /usr/share/keyrings/caddy-stable-archive-keyring.asc
    creates: /usr/share/keyrings/caddy-stable-archive-keyring.gpg

- name: add Caddy repo
  apt_repository:
    repo: "deb [signed-by=/usr/share/keyrings/caddy-stable-archive-keyring.gpg] https://dl.cloudsmith.io/public/caddy/stable/deb/debian any-version main"
    state: present
    filename: caddy-stable
```

### 2.4. Файл плейбука `caddy-deploy.yml`

Создаётся в корне рабочей директории - на одном уровне с `ansible.cfg`, `inventory` и `roles`:

![ansible_caddy_deploy_script.png](assets/ansible_caddy_deploy_script.png)

```yaml
---
- name: Install and configure Caddy webserver   # Любое описание
  hosts: my_servers                              # хосты из файла inventory/hosts
  connection: local                              # аналог -c local, но для плейбуков
  roles:
    - caddy_deploy                               # собственно, роль для выполнения
```

### 2.5. Запуск плейбука

```
$ ansible-playbook caddy-deploy.yml
```

Все задачи отработали успешно: `ok=6 changed=5 unreachable=0 failed=0`.

![ansible_caddy_deploy_script_success.png](assets/ansible_caddy_deploy_script_success.png)

Проверка - веб-сервер поднялся, отдаёт стандартную страницу Caddy:

![ansible_caddy_deploy_script_success_proof_local.png](assets/ansible_caddy_deploy_script_success_proof_local.png)

---

## Часть 3. Домен и настройка Caddyfile

### 3.1. Домен

Для сервера `yippe.hs.vc` уже выдан домен, его A/AAAA-записи указывают на публичный IP машины `31.77.146.182`, поэтому отдельный домен на duckdns.org не регистрировался - `yippe.hs.vc` используется как полноценное доменное имя для Caddy и для получения TLS-сертификата Let's Encrypt (см. раздел «Задание 2.b»).

### 3.2. Шаблон `roles/caddy_deploy/templates/Caddyfile.j2`

```jinja
{{ domain_name }} {
        root * /usr/share/caddy
        file_server

        log {
                output file {{ log.file }}
                format json
                level {{ log.level }}
        }
}
```

### 3.3. Переменные `roles/caddy_deploy/vars/main.yml`

![ansible_caddy_deploy_with_domain.png](assets/ansible_caddy_deploy_with_domain.png)

```yaml
---
# vars file for caddy_deploy

domain_name: yippe.hs.vc

log:                       # Можно поиграться со значениями
    file: /var/log/caddy_access.log
    level: "INFO"
```

### 3.4. Создание конфига из шаблона и перезагрузка сервиса

В `tasks/main.yml` добавлены шаги:

```yaml
- name: Create config file
  template:
    src: templates/Caddyfile.j2          # Откуда берем
    dest: /etc/caddy/Caddyfile           # Куда кладем

- name: Reload with new config
  service:
    name: caddy
    state: reloaded
```

### 3.5. Результат

После повторного запуска плейбука Caddy отдаёт сайт по домену `yippe.hs.vc` (страница приветствия Caddy, сертификат автоматически подписан Let's Encrypt, работает HTTPS):

![ansible_caddy_deploy_with_domain_success_proof.png](assets/ansible_caddy_deploy_with_domain_success_proof.png)

---

## Задание 1. Перевод примера с ad-hoc команд на формат playbook

Требуется: создание файла > изменение содержимого > удаление файла, всё в одном `.yml` (без разделения на `tasks`/`vars`).

![ansible_file_creation_and_removal.png](assets/ansible_file_creation_and_removal.png)

Для этого необходимо использовать builtin.file для создания и удаления файла и builtin.copy для записи текста.

---

## Задание 2.b. Вся работа на удалённом сервере

Выбран вариант **2.b**: Ansible управляет не локальной машиной, а удалённым сервером по SSH.

### 2.b.1. Инвентарь

В `inventory/hosts` добавлен реальный хост:

```ini
[my_servers]
local_server      ansible_host=localhost
yippe             ansible_host=31.77.146.182 ansible_user=<user>
```

Для удалённого хоста ключ `-c local` **не нужен** - Ansible сам выбирает SSH-транспорт.

### 2.b.2. Проверка связи с удалённым сервером

```
$ ansible my_servers -m ping
yippe | SUCCESS => {
    "ansible_facts": {
        "discovered_interpreter_python": "/usr/bin/python3.14"
    },
    "changed": false,
    "ping": "pong"
}
```

![ansible_servers_ping.png](assets/ansible_servers_ping.png)

```
$ ansible my_servers -m setup
```

Сервер ответил, отдача фактов с реального узла: публичный IP `31.77.146.182`, `apparmor: enabled` (в отличие от WSL-машины, где он был `disabled`) - значит это именно удалённая ВМ, а не localhost.

![ansible_servers_setup.png](assets/ansible_servers_setup.png)

### 2.b.3. Установка Caddy на удалённый сервер

Тот же плейбук и та же роль применяются к удалённому хосту - меняется только транспорт подключения:

```yaml
---
- name: Install and configure Caddy webserver
  hosts: my_servers
  become: true               # root для удалённого сервера
  roles:
    - caddy_deploy
```

```
$ ansible-playbook caddy-deploy.yml
```

На сервере `yippe.hs.vc` (IP `31.77.146.182`) Caddy установлен, `/etc/caddy/Caddyfile` сгенерирован из шаблона с доменом `yippe.hs.vc`, сервис перезапущен, сайт доступен по HTTPS с валидным сертификатом Let's Encrypt.

![ansible_caddy_deploy_with_domain_success_proof.png](assets/ansible_caddy_deploy_with_domain_success_proof.png)

---

## Выводы

1. Ansible развёрнут в изолированном venv, настроен через `ansible.cfg` и `inventory/hosts`; ad-hoc команды (`ping`, `setup`, `shell`, `file`) отработали корректно.
2. Установка Caddy автоматизирована через playbook с ролью `caddy_deploy` (init > tasks > vars > templates): шаги предустановки, добавление GPG-ключа и репозитория cloudsmith, установка пакета, генерация `Caddyfile` из Jinja2-шаблона и reload сервиса.
3. Код из ТЗ пришлось адаптировать: `apt_key`/`apt_repository` deprecated в `ansible-core 2.21`, поэтому переход на схему `get_url` + `gpg --dearmor` из официальной документации Caddy.
4. Домен `yippe.hs.vc` (A/AAAA > `31.77.146.182`) использован вместо duckdns.org, так как уже указывает на выданный IP; Caddy автоматически получил TLS-сертификат и поднял сайт по HTTPS.
5. По заданию 2.b вся работа выполнена на удалённом сервере: Ansible подключается по SSH, инвентарь содержит реальный хост, Caddy развёрнут и работает именно там.
