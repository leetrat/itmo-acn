# Отчет по лабораторной работе №1 по курсу «Администрирование компьютерных сетей»

> Выполнили:
>
> Ремнева Алиса (K3360)
>
> Кармазин Арсений (K3361)
>
> Маслов Иван (K3362)
>
> Новицкая Елизавета (K3362)
>
> Толкачев Тимур (K3361)


# Лабораторная работа № 1

## Развёртывание высокодоступного кластера PostgreSQL

![Скриншот 1](media/image11.png)

### 1. Создание Docker-образа PostgreSQL с Patroni

На первом этапе был подготовлен Dockerfile на основе официального образа PostgreSQL 15. Для организации высокодоступного кластера в образ добавлен Patroni с поддержкой ZooKeeper, а также установлены необходимые системные и Python-зависимости.

Для Patroni создано отдельное виртуальное окружение Python. В Docker-образ предусмотрено копирование конфигурационных файлов двух узлов кластера - postgres0.yml и postgres1.yml.

В дальнейшем подготовленный образ будет использоваться для развёртывания двух экземпляров PostgreSQL под управлением Patroni.

### 2. Настройка Docker Compose

```yaml
services:
  pg-master:
    build: .
    image: localhost/postres:patroni
    container_name: pg-master
    restart: always
    hostname: pg-master
    environment:
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: postgres
      PGDATA: '/var/lib/postgresql/data/pgdata'
    expose:
      - 8008
    ports:
      - "5433:5432"
    volumes:
      - pg-master:/var/lib/postgresql/data
    command: patroni /postgres0.yml

  pg-slave:
    image: localhost/postres:patroni
    container_name: pg-slave
    restart: always
    hostname: pg-slave
    expose:
      - 8008
    ports:
      - "5434:5432"
    volumes:
      - pg-slave:/var/lib/postgresql/data
    environment:
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: postgres
      PGDATA: '/var/lib/postgresql/data/pgdata'
    command: patroni /postgres1.yml

  zoo:
    image: confluentinc/cp-zookeeper:7.7.1
    container_name: zoo
    restart: always
    hostname: zoo
    ports:
      - "2181:2181"
    environment:
      ZOOKEEPER_CLIENT_PORT: 2181
      ZOOKEEPER_TICK_TIME: 2000

volumes:
  pg-master:
  pg-slave:
```

На следующем этапе был создан файл docker-compose.yml, описывающий инфраструктуру высокодоступного кластера PostgreSQL.

В конфигурации определены три сервиса: pg-master, pg-slave и zoo.

Сервисы pg-master и pg-slave используют Docker-образ с установленными PostgreSQL 15 и Patroni. Для каждой ноды определены собственные конфигурационные файлы, порты подключения и тома для хранения данных.

Сервис zoo запускает ZooKeeper, который используется Patroni в качестве распределённого хранилища конфигурации кластера (DCS).

Корректность синтаксиса Docker Compose проверена командой docker compose config -q.

![Скриншот 2](media/image33.png)

### 3.1. Настройка первой ноды PostgreSQL

```yaml
scope: my_cluster
name: postgresql0

restapi:
  listen: pg-master:8008
  connect_address: pg-master:8008

zookeeper:
  hosts:
    - zoo:2181

bootstrap:
  dcs:
    ttl: 30
    loop_wait: 10
    retry_timeout: 10
    maximum_lag_on_failover: 10485760
    master_start_timeout: 300
    synchronous_mode: true
    postgresql:
      use_pg_rewind: true
      use_slots: true
      parameters:
        wal_level: replica
        hot_standby: "on"
        wal_keep_size: 128MB
        max_wal_senders: 10
        max_replication_slots: 10
        wal_log_hints: "on"
        archive_mode: "always"
        archive_timeout: 1800s
        archive_command: mkdir -p /tmp/wal_archive && test ! -f /tmp/wal_archive/%f && cp %p /tmp/wal_archive/%f

  pg_hba:
    - host replication replicator 0.0.0.0/0 md5
    - host all all 0.0.0.0/0 md5

postgresql:
  listen: 0.0.0.0:5432
  connect_address: pg-master:5432
  data_dir: /var/lib/postgresql/data/postgresql0
  bin_dir: /usr/lib/postgresql/15/bin
  pgpass: /tmp/pgpass0
  authentication:
    replication:
      username: replicator
      password: rep-pass
    superuser:
      username: postgres
      password: postgres
  parameters:
    unix_socket_directories: '.'

watchdog:
  mode: off

tags:
  nofailover: false
  noloadbalance: false
  clonefrom: false
  nosync: false
```

### 3.2. Настройка второй ноды PostgreSQL

```yaml
scope: my_cluster
name: postgresql1

restapi:
  listen: pg-slave:8008
  connect_address: pg-slave:8008

zookeeper:
  hosts:
    - zoo:2181

bootstrap:
  dcs:
    ttl: 30
    loop_wait: 10
    retry_timeout: 10
    maximum_lag_on_failover: 10485760
    master_start_timeout: 300
    synchronous_mode: true
    postgresql:
      use_pg_rewind: true
      use_slots: true
      parameters:
        wal_level: replica
        hot_standby: "on"
        wal_keep_size: 128MB
        max_wal_senders: 10
        max_replication_slots: 10
        wal_log_hints: "on"
        archive_mode: "always"
        archive_timeout: 1800s
        archive_command: mkdir -p /tmp/wal_archive && test ! -f /tmp/wal_archive/%f && cp %p /tmp/wal_archive/%f

  pg_hba:
    - host replication replicator 0.0.0.0/0 md5
    - host all all 0.0.0.0/0 md5

postgresql:
  listen: 0.0.0.0:5432
  connect_address: pg-slave:5432
  data_dir: /var/lib/postgresql/data/postgresql1
  bin_dir: /usr/lib/postgresql/15/bin
  pgpass: /tmp/pgpass1
  authentication:
    replication:
      username: replicator
      password: rep-pass
    superuser:
      username: postgres
      password: postgres
  parameters:
    unix_socket_directories: '.'

watchdog:
  mode: off

tags:
  nofailover: false
  noloadbalance: false
  clonefrom: false
  nosync: false
```

Для настройки двух узлов кластера созданы конфигурационные файлы postgres0.yml и postgres1.yml.

В каждом файле определены уникальные имена узлов, сетевые адреса Patroni и PostgreSQL, а также отдельные каталоги хранения данных.

Оба узла используют единое имя кластера my_cluster и подключаются к ZooKeeper по адресу zoo:2181.

Для совместимости с PostgreSQL 15 параметр wal_keep_segments заменён на wal_keep_size.

### 4. Сборка Docker-образа

![Скриншот 3](media/image32.png)

Выполненное успешно

### 5. Запуск контейнеров: docker compose up -d

![Скриншот 4](media/image17.png)

### 6. Проверка состояния контейнеров: docker compose ps

![Скриншот 5](media/image16.png)

После запуска кластера выполнена команда docker compose ps, позволяющая проверить состояние контейнеров.

Установлено, что все три контейнера (pg-master, pg-slave и zoo) находятся в состоянии Up.

PostgreSQL-ноды доступны через опубликованные порты 5433 и 5434, а ZooKeeper использует порт 2181.

Далее выполнена проверка логов для подтверждения корректной работы сервисов.

### 7. Проверка работы ZooKeeper

![Скриншот 6](media/image20.png)

Для проверки работоспособности ZooKeeper были проанализированы логи контейнера zoo. В результате установлено, что сервер успешно инициализирован, административный интерфейс запущен, а клиентский порт 2181 открыт для подключений. Критических ошибок при запуске не обнаружено.

### 8.1. Проверка лидера PostgreSQL: docker compose logs --tail=10 pg-master

![Скриншот 7](media/image18.png)

Для определения роли первой ноды были проанализированы логи Patroni. В результате установлено, что нода postgresql0 получила роль лидера кластера и удерживает блокировку лидерства в ZooKeeper. Повторяющиеся сообщения I am (postgresql0), the leader with the lock подтверждают, что Patroni продолжает работать в роли лидера.

### 8.2. Проверка реплики PostgreSQL: docker compose logs --tail=10 pg-slave

![Скриншот 8](media/image29.png)

Для проверки состояния второй ноды были проанализированы логи контейнера pg-slave.

В логах Patroni обнаружено сообщение I am (postgresql1), a secondary, and following a leader (postgresql0).

Данное сообщение подтверждает, что нода postgresql1 работает в роли реплики и следует за лидером postgresql0.

Таким образом, обе PostgreSQL-ноды успешно запущены и распределили между собой роли лидера и реплики.

### 9. Проверка состояния кластера через Patroni: docker exec pg-master patronictl -c /postgres0.yml list

![Скриншот 9](media/image27.png)

Для проверки состояния кластера использована команда docker exec pg-master patronictl -c /postgres0.yml list.

В результате установлено, что кластер my_cluster содержит два узла PostgreSQL.

Узел postgresql0 (pg-master) получил роль Leader и находится в состоянии running.

Узел postgresql1 (pg-slave) получил роль Sync Standby и находится в состоянии streaming, что подтверждает работу потоковой репликации.

Значение Lag = 0 указывает на отсутствие зафиксированного отставания реплики на момент проверки.

Таким образом, кластер PostgreSQL под управлением Patroni успешно развёрнут и настроен.

**Порты 8008 и 5432 вынесены в разные директивы, expose и ports. По сути, если записать 8008 в ports, то он тоже станет exposed. В чем разница?**

Expose указывает внутренний порт контейнера, но не публикует его на хостовой машине, а ports позволяет обращаться к контейнеру через порт хоста. В лабораторной expose используется для порта 8008 (REST API Patroni), а ports - для публикации порта PostgreSQL 5432 через порты 5433 и 5434 на MacBook. Таким образом, основное отличие заключается в том, что expose не предоставляет доступ через хост, а ports обеспечивает его.

**При обычном перезапуске композ-проекта, будет ли сбилден заново образ? А если предварительно отредактировать файлы postgresX.yml? А если содержимое самого Dockerfile? Почему?**

При обычном перезапуске Docker Compose образ не пересобирается, а используются уже существующие образы. Если изменить файлы postgres0.yml или postgres1.yml, изменения не применятся автоматически, поскольку эти файлы копируются внутрь образа при сборке с помощью команды COPY. Аналогично, при изменении Dockerfile существующий образ останется прежним. Чтобы изменения вступили в силу, необходимо пересобрать образ и пересоздать контейнеры, например с помощью команды docker compose up -d --build. Обычный перезапуск не вызывает пересборку, поскольку Docker использует ранее созданный образ.

## Часть 2

![Скриншот 10](media/image26.png)

Для работы с базой данных использована программа DBeaver. Было настроено подключение к первой ноде PostgreSQL по адресу localhost:5433. Проверка соединения завершилась успешно. Сервер PostgreSQL версии 15.19 доступен для выполнения SQL-запросов.

![Скриншот 11](media/image23.png)

С помощью DBeaver были настроены подключения к двум узлам PostgreSQL. Первая нода доступна по адресу localhost:5433, вторая - по адресу localhost:5434. Для обоих подключений использовалась база данных postgres и пользователь postgres. Проверка соединений завершилась успешно.

![Скриншот 12](media/image21.png)

На ведущей ноде PostgreSQL через SQL-редактор DBeaver была создана таблица my_first_replication, содержащая три столбца: id, my_data и my_comment. Команда CREATE TABLE выполнена успешно.

![Скриншот 13](media/image25.png)

После создания таблицы my_first_replication в неё была добавлена одна запись с помощью команды INSERT INTO. Операция выполнена на ведущей ноде PostgreSQL.

![Скриншот 14](media/image22.png)

После создания таблицы my_first_replication и добавления записи был выполнен запрос SELECT \* FROM my_first_replication. В результате получена строка с ранее добавленными данными, что подтверждает успешное выполнение операций записи и чтения на ведущей ноде PostgreSQL.

![Скриншот 15](media/image9.png)

Для проверки репликации на второй ноде был выполнен запрос SELECT \* FROM my_first_replication. В результате получена таблица с ранее добавленной записью. Таблица и данные появились на второй ноде автоматически, что подтверждает корректную работу репликации.

![Скриншот 16](media/image31.png)

На второй ноде была выполнена попытка добавления новой записи в таблицу my_first_replication с помощью команды INSERT INTO. В результате получена ошибка, поскольку вторая нода работает в режиме read-only. Таким образом, реплика позволяет читать данные, но не позволяет их изменять.

## Часть 3

### 1. Добавление HAProxy в Docker Compose

![Скриншот 17](media/image13.png)

В файл docker-compose.yml был добавлен сервис HAProxy. Порт 5432 используется для подключения к базе данных, а порт 7000 для просмотра статистики HAProxy.

### 2. Настройка конфигурационного файла haproxy.cfg

![Скриншот 18](media/image28.png)

Для настройки был создан конфигурационный файл haproxy.cfg. В нём указаны адреса двух нод и параметры проверки их состояния. Проверка выполняется через порт 8008. HAProxy направляет подключения на ведущую ноду кластера.

![Скриншот 19](media/image3.png)

Файл сохранился с нужным расширением, а проверка Docker Compose прошла без ошибок

### 3. Перезапуск проекта и проверка работы кластера

![Скриншот 20](media/image19.png)

После добавления HAProxy проект был перезапущен. Для проверки состояния контейнеров выполнена команда docker compose ps. Все четыре контейнера успешно запущены.

![Скриншот 21](media/image8.png)

После перезапуска проекта была выполнена проверка состояния кластера с помощью Patroni. Нода pg-master сохранила роль лидера, а pg-slave продолжила работать в роли реплики. Отставание реплики отсутствует, что подтверждает корректную работу репликации.

![Скриншот 22](media/image24.png)

![Скриншот 23](media/image15.png)

Для проверки работы ZooKeeper были просмотрены логи контейнера zoo. Сервис успешно запущен, критических ошибок не обнаружено. Также были проверены логи HAProxy. При запуске обе ноды временно были недоступны. После запуска PostgreSQL ведущая нода успешно прошла проверку доступности и получила статус UP. HAProxy готов принимать подключения.

### 4. Подключение к базе данных через HAProxy

![Скриншот 24](media/image12.png)

![Скриншот 25](media/image7.png)

В программе DBeaver было создано новое подключение к PostgreSQL через HAProxy по адресу 5432. Проверка соединения завершилась успешно.

![Скриншот 26](media/image6.png)

Через новое подключение к PostgreSQL был выполнен запрос SELECT \* FROM my_first_replication. В результате получена ранее добавленная запись.

## Итоговое задание. Проверка отказоустойчивости кластера

![Скриншот 27](media/image2.png)

Перед отключением ведущей ноды было проверено текущее состояние кластера. На момент проверки pg-master является лидером, а pg-slave работает в роли реплики. Отставание реплики отсутствует.

![Скриншот 28](media/image30.png)

С помощью команды docker stop pg-master была принудительно остановлена ведущая нода PostgreSQL. После выполнения команды docker compose ps -a установлено, что контейнер pg-master остановлен, а остальные контейнеры продолжают работать.

![Скриншот 29](media/image1.png)

После отключения pg-master была повторно выполнена проверка состояния кластера. Нода pg-slave, которая ранее являлась репликой, автоматически получила роль лидера. Таким образом, произошло переключение ведущей ноды без ручного вмешательства.

![Скриншот 30](media/image5.png)

После отключения ведущей ноды были проанализированы логи Patroni и HAProxy. Нода pg-slave получила роль нового лидера кластера. HAProxy обнаружил изменение состояния нод и начал направлять подключения на pg-slave. Прежняя ведущая нода получила статус DOWN.

![Скриншот 31](media/image4.png)

После отключения первоначальной ведущей ноды был повторно выполнен запрос SELECT через HAProxy. Ранее добавленная запись осталась доступной. Таким образом, после автоматической смены лидера возможность чтения данных сохранилась.

![Скриншот 32](media/image10.png)

Для проверки возможности записи данных после отключения pg-master был выполнен запрос INSERT INTO через HAProxy. Новая запись успешно добавлена в таблицу my_first_replication.

![Скриншот 33](media/image14.png)

После добавления новой записи был повторно выполнен запрос SELECT. В результате получены две записи. Это подтверждает, что после отключения первоначальной ведущей ноды сохранилась возможность чтения и записи данных через HAProxy.

## Вывод

В ходе лабораторной работы был развёрнут высокодоступный кластер PostgreSQL с использованием Docker, Patroni, ZooKeeper и HAProxy. Была проверена репликация данных между двумя нодами и подтверждена невозможность записи данных на реплике. С помощью HAProxy была настроена единая точка подключения к базе данных. При отключении ведущей ноды вторая нода автоматически получила роль лидера. После переключения ранее добавленные данные остались доступны, а запись новых данных прошла успешно.
