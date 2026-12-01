# Отчет по лабораторной работе №2 по курсу «Администрирование компьютерных сетей»

**Выполнили:**
- Ремнева Алиса (K3360)
- Кармазин Арсений (K3361)
- Маслов Иван (K3362)
- Новицкая Елизавета (K3362)
- Толкачев Тимур (K3361)

---

## 1. Задача

Подключить к тестовому сервису **Nextcloud** мониторинг и логирование, визуализировать результаты в **Grafana**:

1. Собрать логи Nextcloud в **Loki** через **Promtail**.
2. Настроить **Zabbix**: импортировать шаблон, добавить хост `nextcloud`, проверить метрику `nextcloud.ping` и триггер maintenance mode.
3. Подключить к Grafana датасорсы Loki и Zabbix, исследовать данные в Explore.
4. Создать два дашборда: цветная плашка статуса (Zabbix) и таблица логов (Loki).
5. Ответить на теоретические вопросы.

---

## 2. Описание стенда

### 2.1 Состав сервисов

| Сервис | Образ | Порт | Назначение |
|--------|-------|------|------------|
| `nextcloud` | `nextcloud:29.0.6` | 8080 | тестовый сервис, источник логов |
| `loki` | `grafana/loki:2.9.0` | 3100 | хранилище и обработчик логов |
| `promtail` | `grafana/promtail:2.9.0` | 9080 (внутри) | сборщик логов, читает общий volume |
| `grafana` | `grafana/grafana:11.2.0` | 3000 | визуализация метрик и логов |
| `postgres-zabbix` | `postgres:15` | - | БД Zabbix |
| `zabbix-server` | `zabbix/zabbix-server-pgsql:ubuntu-6.4-latest` | 10051 | бэкенд мониторинга |
| `zabbix-web-nginx-pgsql` | `zabbix/zabbix-web-nginx-pgsql:ubuntu-6.4-latest` | 8082 | веб-интерфейс и API Zabbix |

Общий Docker-volume `nc-data` монтируется одновременно в Nextcloud (`/var/www/html/data`) и в Promtail (`/opt/nc_data`) - именно так агент получает доступ к `nextcloud.log` без сети.

### 2.2 Файлы проекта

```
lab_2/
├── docker-compose.yml      # описание стенда
├── promtail_config.yml     # конфигурация сборщика логов
├── template.yml            # шаблон Zabbix для импорта
├── report.md               # этот отчёт
├── assets/                 # скриншоты
└── scripts/                # скрипты-хелперы
```

Полное содержимое конфигурационных файлов: [`docker-compose.yml`](docker-compose.yml), [`promtail_config.yml`](promtail_config.yml), [`template.yml`](template.yml).

### 2.3 Запуск

```powershell
docker compose pull
docker compose up -d
docker compose ps
```

В данном окружении Docker не был установлен, поэтому стенд поднят внутри **WSL2 (Arch Linux) с rootless Docker** - скрипты [`scripts/wsl-rootless-docker.sh`](scripts/wsl-rootless-docker.sh) и [`scripts/wsl-start-stack.sh`](scripts/wsl-start-stack.sh). Порты WSL пробрасываются на `localhost` Windows, поэтому все веб-интерфейсы открываются обычным браузером.

![Контейнеры запущены](assets/00-docker-compose-ps.png)

*Рисунок 1 - результат `docker compose ps`: все сервисы в статусе `Up`.*

---

## 3. Ход работы

### 3.1 Часть 1. Логирование

**Шаг 1.** Создан `docker-compose.yml`:
```yaml
services:
  nextcloud:
    image: nextcloud:29.0.6
    container_name: nextcloud
    ports:
      - "8080:80"
    volumes:
      - nc-data:/var/www/html/data
    restart: unless-stopped

  loki:
    image: grafana/loki:2.9.0
    container_name: loki
    ports:
      - "3100:3100"
    command: -config.file=/etc/loki/local-config.yaml
    restart: unless-stopped

  promtail:
    image: grafana/promtail:2.9.0
    container_name: promtail
    volumes:
      - nc-data:/opt/nc_data
      - ./promtail_config.yml:/etc/promtail/config.yml:ro
    command: -config.file=/etc/promtail/config.yml
    depends_on:
      - loki
    restart: unless-stopped

  grafana:
    image: grafana/grafana:11.2.0
    container_name: grafana
    environment:
      - GF_PATHS_PROVISIONING=/etc/grafana/provisioning
      - GF_AUTH_ANONYMOUS_ENABLED=true
      - GF_AUTH_ANONYMOUS_ORG_ROLE=Admin
    command: /run.sh
    ports:
      - "3000:3000"
    depends_on:
      - loki
    restart: unless-stopped

  postgres-zabbix:
    image: postgres:15
    container_name: postgres-zabbix
    environment:
      POSTGRES_USER: zabbix
      POSTGRES_PASSWORD: zabbix
      POSTGRES_DB: zabbix
    volumes:
      - zabbix-db:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD", "pg_isready", "-U", "zabbix"]
      interval: 10s
      retries: 5
      start_period: 5s
    restart: unless-stopped

  zabbix-server:
    image: zabbix/zabbix-server-pgsql:ubuntu-6.4-latest
    container_name: zabbix-back
    ports:
      - "10051:10051"
    depends_on:
      - postgres-zabbix
    environment:
      POSTGRES_USER: zabbix
      POSTGRES_PASSWORD: zabbix
      POSTGRES_DB: zabbix
      DB_SERVER_HOST: postgres-zabbix
    restart: unless-stopped

  zabbix-web-nginx-pgsql:
    image: zabbix/zabbix-web-nginx-pgsql:ubuntu-6.4-latest
    container_name: zabbix-front
    ports:
      - "8082:8080"
    depends_on:
      - postgres-zabbix
    environment:
      POSTGRES_USER: zabbix
      POSTGRES_PASSWORD: zabbix
      POSTGRES_DB: zabbix
      DB_SERVER_HOST: postgres-zabbix
      ZBX_SERVER_HOST: zabbix-back
    restart: unless-stopped

volumes:
  nc-data:
  zabbix-db:

```

**Шаг 2.** Создан `promtail_config.yml`:

```yaml
clients:
  - url: http://loki:3100/loki/api/v1/push
scrape_configs:
  - job_name: system
    static_configs:
      - targets: [localhost]
        labels:
          job: nextcloud_logs
          __path__: /opt/nc_data/*.log
```

Метка `job=nextcloud_logs` затем используется как индекс при запросах в Grafana.

**Шаг 3.** После `docker compose up -d` проверено, что все контейнеры запущены, а Promtail подключился к Loki.

**Шаг 4.** Инициализация Nextcloud через `http://localhost:8080`: создана учётка администратора, выполнена установка. После этого в каталоге данных появился файл `nextcloud.log`:

```powershell
docker exec nextcloud tail -n 5 /var/www/html/data/nextcloud.log
```

![Лог Nextcloud](assets/03-nextcloud-log.png)

*Вывод терминала: содержимое `nextcloud.log` внутри контейнера.*

![Установка Nextcloud](assets/01-nextcloud-setup.png)

*Рисунок 2 - первичная настройка Nextcloud.*

![Nextcloud после установки](assets/02-nextcloud-files.png)

*Рисунок 3 - веб-интерфейс Nextcloud после установки.*

**Шаг 5.** Проверка, что Promtail подцепил файл логов:

```powershell
docker logs promtail | Select-String "Seeked"
```

![Promtail подключил log-файл](assets/04-promtail-seeked.png)

*Рисунок 4 - в логах Promtail присутствует строка `Seeked /opt/nc_data/nextcloud.log`.*

---

### 3.2 Часть 2. Мониторинг

**Шаг 1.** Подключение к Zabbix: `http://localhost:8082`, креды `Admin / zabbix`.

![Вход в Zabbix](assets/05-zabbix-login.png)

*Рисунок 5 - страница входа в Zabbix.*

**Шаг 2.** В разделе **Data collection > Templates** выполнен импорт файла `template.yml`.
![Импорт шаблона](assets/06-zabbix-template-import.png)

*Рисунок 6 - диалог импорта шаблона `Test ping template`: файл выбран, результат импорта - `Updated`.*

**Шаг 3.** Разрешили короткое имя `nextcloud` внутри Docker-сети Nextcloud:

```powershell
docker exec -u www-data nextcloud php occ config:system:set trusted_domains 1 --value="nextcloud"
```

Без этой команды HTTP-агент Zabbix не сможет обратиться к хосту по имени контейнера.

**Шаг 4.** Создан хост `nextcloud` в группе `Applications` с подключённым шаблоном `Templates/Applications > Test ping template`.

![Хост nextcloud](assets/07-zabbix-host.png)

*Рисунок 7 - хост `nextcloud` с подключённым шаблоном.*

**Шаг 5.** В **Monitoring > Latest data** появилось значение `healthy` (числовая копия - `1`).

![Latest data](assets/08-zabbix-latest-data.png)

*Рисунок 8 -  `Nextcloud: ping service` со значением `healthy`.*

**Шаг 6 (проверка триггера).** Включён maintenance mode и затем выключен обратно:

```powershell
docker exec -u www-data nextcloud php occ maintenance:mode --on
docker exec -u www-data nextcloud php occ maintenance:mode --off
```

![Проблемы в Zabbix](assets/09-zabbix-problems.png)

*Рисунок 9 - раздел Monitoring > Problems: при включённом maintenance mode триггер находится в статусе Problem (`Nextcloud is in maintenance mode`, severity Disaster); после `--off` он переходит в Resolved.*

---

### 3.3 Часть 3. Визуализация

**Шаг 1.** Установлен плагин Zabbix для Grafana. Штатная команда `grafana cli plugins install alexanderzobnin-zabbix-app` внутри контейнера не сработала: из Docker-сети нет маршрута к `grafana.com` (`no route to host`). Поэтому архив плагина скачан на хосте Windows и скопирован в контейнер:

```powershell
python scripts\download-plugin.py
wsl -e sh /mnt/c/Users/zalof/Projects/Programming/lab_2/scripts/wsl-install-plugin.sh  # docker cp + restart
```

После перезапуска в **Administration > Plugins** плагин и его датасорс активированы (Enable). Подробности - в [`scripts/wsl-install-plugin.sh`](scripts/wsl-install-plugin.sh).

![Плагин Zabbix](assets/10-grafana-plugins.png)

*Рисунок 10 - плагин `Zabbix` включён.*

**Шаг 2.** Добавлены два датасорса в **Connections > Data sources**:

| Имя | Тип | URL | Проверка |
|-----|-----|-----|----------|
| Loki | Loki | `http://loki:3100` | Save & Test - OK |
| Zabbix | Zabbix | `http://zabbix-front:8080/api_jsonrpc.php` | Username `Admin`, Password `zabbix`, Save & Test - OK |

Важный нюанс: если датасорс создан **до** установки плагина, пароль в `secureJsonData` не сохраняется и запросы падают с `Not authorized`. После установки плагина учётные данные нужно записать повторно.

![Датасорсы](assets/11-grafana-datasources.png)

*Рисунок 11 - датасорсы Loki и Zabbix подключены.*

**Шаг 3.** Исследование данных в **Explore**.

Loki - запрос по метке:

```logql
{job="nextcloud_logs"}
```

![Explore Loki](assets/12-grafana-explore-loki.png)

*Рисунок 12 - логи Nextcloud в Explore через Loki.*

Zabbix - выбор группы `Applications`, хоста `nextcloud` и числового  `Nextcloud: ping numeric` (query type **Metrics**):

![Explore Zabbix](assets/13-grafana-explore-zabbix.png)

*Рисунок 13 - данные Zabbix в Explore: график метрики `nextcloud.ping.numeric`.*


**Шаг 4.** Созданы два дашборда.

1. **Zabbix status** - панель `Stat` с цветной плашкой. Источник: Zabbix, числовой  `nextcloud.ping.numeric`. Значения `1`/`0` mapped в `healthy`/`unhealthy` и окрашены в зелёный/красный.
2. **Nextcloud logs** - панель `Logs`/`Table` с запросом `{job="nextcloud_logs"}`, столбцы `time` и `line`.

![Дашборд Zabbix](assets/14-dashboard-zabbix.png)

*Рисунок 14 - дашборд со цветной плашкой состояния сервиса.*

![Дашборд Loki](assets/15-dashboard-loki.png)

*Рисунок 15 - дашборд с таблицей логов Nextcloud.*

---

## 4. Примеры запросов

**Loki (LogQL):**

```logql
# все логи Nextcloud
{job="nextcloud_logs"}

# только строки с ошибками
{job="nextcloud_logs"} |= "error"

# по имени файла вместо метки
{filename="/opt/nc_data/nextcloud.log"}

# количество сообщений за 5 минут
count_over_time({job="nextcloud_logs"}[5m])
```

**Zabbix:** `nextcloud.ping` возвращает текст `healthy` / `unhealthy` и используется триггером; `nextcloud.ping.numeric` возвращает `1` / `0` и используется цветной плашкой в Grafana.

---

## 5. Ответы на вопросы

### 5.1 Чем SLO отличается от SLA?

**SLI** (Service Level Indicator) - измеряемый показатель качества: доступность, задержка, доля успешных запросов.  
**SLO** (Service Level Objective) - **внутренняя цель** для SLI, например "доступность 99,9 % в месяц". Это ориентир для команды и основа error budget.  
**SLA** (Service Level Agreement) - **внешнее соглашение с клиентом**: зафиксированные обязательства, время реакции и санкции за нарушение.

Проще говоря: SLO - "мы хотим держать 99,9 %", SLA - "мы обещаем клиенту 99,5 % и платим штраф, если не удержим".

### 5.2 Чем отличается инкрементальный бэкап от дифференциального?

Оба сохраняют только изменения, но отсчёт идёт по-разному:

- **Инкрементальный** - копируются изменения с момента **последнего бэкапа любого типа** (полного или инкрементального). Самый быстрый и экономный по месту, но восстановление требует полный бэкап + **всю цепочку** инкрементов; потеря любого звена ломает восстановление.
- **Дифференциальный** - копируются изменения с момента **последнего полного бэкапа**. Занимает больше места, чем инкрементальный (объём растёт со временем), но восстановление быстрее: достаточно полного бэкапа и **последнего** дифференциального.

| Параметр | Инкрементальный | Дифференциальный |
|----------|-----------------|------------------|
| От чего считается | от предыдущего бэкапа | от последнего полного |
| Скорость создания | самая высокая | ниже |
| Место на диске | минимальное | больше |
| Восстановление | медленное (полный + цепочка) | быстрое (полный + последний) |

### 5.3 В чем разница между мониторингом и observability?

**Мониторинг** - сбор и анализ **заранее определённых** метрик с известными порогами и алертами. Он отвечает на известные вопросы: "сервис доступен?", "CPU > 90 %?". Это реактивное наблюдение за известными сценариями отказов.

**Observability** (наблюдаемость) - свойство системы отвечать на **новые, заранее не известные** вопросы по её выходным данным. Основа - три опоры: **метрики, логи, трассировки**, сохраняемые с высокой кардинальностью. Observability - это не набор дашбордов, а возможность расследовать "почему сломалось" без предварительного предсказания сценария.

Пример из этой лабораторной: Zabbix с `nextcloud.ping` и триггером - классический **мониторинг**. А связка Loki + Promtail + Explore в Grafana, где можно выбрать любую метку и построить произвольный запрос, **observability**.

---

## 6. Итоги

В ходе лабораторной работы развёрнут полноценный стенд из семи контейнеров. Настроена приёмка логов Nextcloud в Loki через Promtail с общим Docker-volume, адаптированный под это шаблон Zabbix позволил получать статус сервиса и реагировать на включение maintenance mode. В Grafana подключены оба датасорса, выполнен разбор данных в Explore и собраны два дашборда.

Практически проверены три сценария: нормальная работа (`healthy`, логи идут), отказ (`unhealthy`, триггер в Problems) и восстановление (resolve). Дополнительно освоен автоматизированный способ получения скриншотов через Playwright и Microsoft Edge - он позволяет воспроизводимо фиксировать состояние интерфейсов без ручного снятия каждого экрана.
