# Дипломная работа — отказоустойчивая инфраструктура сайта в Yandex Cloud

- **Автор:** Чернов Павел Михайлович
- **Курс:** «Системный администратор», Нетология
- **Дата проведения основных проверок:** 16–17 декабря 2026 г.

[Задание дипломной работы](https://github.com/netology-code/sys-diplom/tree/diplom-zabbix)

## 1. Цель работы

Развернуть в Yandex Cloud инфраструктуру для размещения сайта с балансировкой нагрузки, мониторингом, централизованным сбором журналов и резервным копированием. Создание облачных ресурсов автоматизировано с помощью Terraform, установка и настройка программного обеспечения — с помощью Ansible.

Веб-серверы размещены в разных зонах доступности и не имеют публичных IP-адресов. Для доступа администратора используется bastion-хост. Доступность сайта при остановке одного из веб-серверов проверена экспериментально.

## 2. Адреса сервисов

Адреса актуальны на момент итоговой проверки 17 декабря 2026 г.

| Сервис | Адрес | Назначение |
|---|---|---|
| Сайт через Application Load Balancer | [http://89.169.157.114/](http://89.169.157.114/) | Публичный сайт |
| Zabbix | [http://153.51.183.30/](http://153.51.183.30/) | Веб-интерфейс мониторинга |
| Kibana | [http://153.51.186.163:5601/](http://153.51.186.163:5601/) | Просмотр журналов Nginx |
| Bastion | `62.84.124.125:22` | Администрирование по SSH с разрешённого IP |
| Elasticsearch | `elasticsearch.ru-central1.internal:9200` | Внутреннее хранилище журналов |

Публичные адреса виртуальных машин могут изменяться. Актуальные значения доступны через `terraform output` и `yc compute instance list`.

Доступ к Kibana ограничен группой безопасности по разрешённому IP-адресу. Для проверки преподавателем необходимо согласовать доступ с его IP. Учётные данные Zabbix передаются отдельно, не через публичный репозиторий.

> Инфраструктура является учебным стендом. Веб-интерфейсы используют HTTP, а защита Elasticsearch на уровне приложения отключена. Доступ к служебным портам ограничен сетевыми правилами. Для эксплуатации в production необходимы TLS, аутентификация Elastic Stack и дополнительное ограничение доступа к административным интерфейсам.

## 3. Архитектура инфраструктуры

```mermaid
flowchart TB
    U["Пользователь"] -->|"HTTP :80"| ALB
    A["Администратор"] -->|"SSH :22 · разрешённый IP"| B

    subgraph VPC["Yandex Cloud · VPC diplom-network"]
        ALB["Application Load Balancer<br/>89.169.157.114"]

        subgraph ZA["ru-central1-a"]
            subgraph PA["public-a · 10.10.10.0/24"]
                B["Bastion<br/>10.10.10.22"]
            end
            subgraph PRA["private-a · 10.10.30.0/24"]
                W1["web-1<br/>10.10.30.31<br/>Nginx + Filebeat"]
            end
        end

        subgraph ZE["ru-central1-e"]
            subgraph PRE["private-e · 10.10.60.0/24"]
                W2["web-2<br/>10.10.60.16<br/>Nginx + Filebeat"]
                ES["Elasticsearch<br/>10.10.60.35"]
            end
        end

        subgraph ZD["ru-central1-d"]
            subgraph PD["public-d · 10.10.50.0/24"]
                Z["Zabbix + PostgreSQL<br/>10.10.50.29"]
                K["Kibana<br/>10.10.50.26"]
            end
        end

        NAT["NAT Gateway"]
        ALB -->|"HTTP :80 + health check"| W1
        ALB -->|"HTTP :80 + health check"| W2
        B -.->|"SSH"| W1
        B -.->|"SSH"| W2
        B -.->|"SSH"| ES
        B -.->|"SSH"| Z
        B -.->|"SSH"| K
        W1 -->|"Filebeat :9200"| ES
        W2 -->|"Filebeat :9200"| ES
        K -->|"HTTP :9200"| ES
        Z -.->|"Agent :10050"| W1
        Z -.->|"Agent :10050"| W2
        Z -.->|"Agent :10050"| ES
        Z -.->|"Agent :10050"| K
        B -.->|"Active agent :10051"| Z
        W1 -.-> NAT
        W2 -.-> NAT
        ES -.-> NAT
    end
    NAT --> I["Интернет<br/>исходящие подключения"]
    A -->|"HTTP :80"| Z
    A -->|"HTTP :5601 · разрешённый IP"| K
    Z -.->|"HTTP-проверка сайта"| ALB
```

Zabbix Agent 2 установлен на всех шести виртуальных машинах, включая сам сервер Zabbix. Резервное копирование boot-дисков всех ВМ выполняется по единому расписанию.

## 4. Создание инфраструктуры в Terraform

### 4.1. Сеть и подсети

Создана одна виртуальная сеть `diplom-network`. Для приватных подсетей настроены таблица маршрутизации и NAT Gateway, обеспечивающий исходящий доступ в интернет без назначения публичного IP виртуальным машинам.

| Подсеть | Зона доступности | CIDR | Назначение |
|---|---|---|---|
| public-a | ru-central1-a | 10.10.10.0/24 | Bastion, ALB |
| public-b | ru-central1-b | 10.10.20.0/24 | Резервная подсеть |
| private-a | ru-central1-a | 10.10.30.0/24 | web-1 |
| private-b | ru-central1-b | 10.10.40.0/24 | Резервная подсеть |
| public-d | ru-central1-d | 10.10.50.0/24 | Zabbix, Kibana, ALB |
| private-e | ru-central1-e | 10.10.60.0/24 | web-2, Elasticsearch |

При создании инфраструктуры возникло ограничение размещения ВМ в зоне ru-central1-b. В итоговой конфигурации использованы зоны ru-central1-a, ru-central1-d и ru-central1-e. Веб-серверы остались в разных зонах, а неиспользуемые подсети зоны b сохранены.

Подтверждение: [план создания сети](img/08_network_terraform_plan.png), [созданные подсети](img/10_network_subnets.png).

### 4.2. Виртуальные машины

| ВМ | Зона | Внутренний IP | Публичный IP | vCPU | RAM |
|---|---|---|---|---|---:|
| bastion | ru-central1-a | 10.10.10.22 | 62.84.124.125 | 2 | 2 ГБ |
| web-1 | ru-central1-a | 10.10.30.31 | — | 2 | 2 ГБ |
| web-2 | ru-central1-e | 10.10.60.16 | — | 2 | 2 ГБ |
| elasticsearch | ru-central1-e | 10.10.60.35 | — | 2 | 4 ГБ |
| zabbix | ru-central1-d | 10.10.50.29 | 153.51.183.30 | 2 | 4 ГБ |
| kibana | ru-central1-d | 10.10.50.26 | 153.51.186.163 | 2 | 4 ГБ |

- Операционная система: Ubuntu 24.04 LTS.
- Платформа: standard-v3, гарантированная доля vCPU — 20%.
- Загрузочный диск каждой ВМ: network-hdd, 10 ГиБ.
- Образ ОС зафиксирован в Terraform, чтобы избежать незапланированной замены ВМ при изменении семейства образов.
- В итоговой конфигурации для всех ВМ установлено `preemptible = false`.

![Созданные виртуальные машины](img/21_all_vms_running.png)

[Подтверждение непрерываемого режима работы всех ВМ](img/100_all_vms_nonpreemptible_verified.png)

### 4.3. Группы безопасности

| Группа | Разрешённые входящие подключения |
|---|---|
| bastion-sg | SSH 22 только с IP администратора (/32) |
| alb-sg | HTTP 80 для пользователей и трафик проверок состояния |
| web-sg | HTTP 80 от ALB и проверки состояния, SSH 22 от bastion, Zabbix Agent 10050 от Zabbix |
| zabbix-sg | HTTP 80 для веб-интерфейса, SSH 22 от bastion, TCP 10051 из внутренней сети для активных проверок, TCP 10050 для локального мониторинга |
| elasticsearch-sg | TCP 9200 от веб-серверов и Kibana, SSH 22 от bastion, TCP 10050 от Zabbix |
| kibana-sg | TCP 5601 с разрешённого IP администратора, SSH 22 от bastion, TCP 10050 от Zabbix |

Для ВМ разрешён исходящий трафик. У веб-серверов и Elasticsearch отсутствуют публичные IP-адреса.

[Список групп безопасности](img/13_security_groups_list.png) · [Правила доступа к Kibana](img/62_kibana_security_group_verified.png)

### 4.4. Балансировщик нагрузки

Создан Application Load Balancer с публичным HTTP-listener на порту 80. Настроены Target Group, Backend Group, HTTP Router и Virtual Host. Балансировщик направляет запросы на два Nginx-сервера с одинаковым содержимым сайта.

Параметры health check: HTTP-запрос к пути `/`, интервал 5 секунд, тайм-аут 3 секунды, порог успешных и неуспешных проверок — 2.

![Проверка состояния серверов в ALB](img/33_alb_backend_healthcheck.png)

![Сайт через публичный адрес балансировщика](img/32_alb_website_browser.png)

Подтверждение: [создание ALB](img/30_alb_created.png), [HTTP 200 через ALB](img/31_alb_curl_200.png).

## 5. Автоматизация настройки серверов через Ansible

Ansible запускается с bastion-хоста. Подключение к остальным ВМ осуществляется по внутренним FQDN и SSH-ключу. Сам bastion управляется локально.

Структура проекта:

```text
.
├── terraform/                  # Облачная инфраструктура
│   ├── compute.tf
│   ├── security.tf
│   ├── alb.tf
│   ├── snapshots.tf
│   ├── providers.tf
│   ├── variables.tf
│   ├── outputs.tf
│   └── ...
├── ansible/
│   ├── ansible.cfg
│   ├── inventory.ini
│   ├── requirements.yml
│   ├── site.yml               # Общий playbook
│   ├── nginx.yml
│   ├── zabbix.yml
│   ├── docker.yml
│   ├── elasticsearch.yml
│   ├── kibana.yml
│   ├── filebeat.yml
│   └── roles/
│       ├── nginx/
│       ├── zabbix_server/
│       ├── zabbix_agent/
│       ├── docker/
│       ├── elasticsearch/
│       ├── kibana/
│       └── filebeat/
├── img/                       # Скриншоты выполнения и проверок
├── .gitignore
└── README.md
```

HTML-файл сайта находится в [ansible/roles/nginx/files/index.html](ansible/roles/nginx/files/index.html). Настройки Nginx, Zabbix и Filebeat хранятся в ролях. Для PostgreSQL используется коллекция `community.postgresql` версии 3.3.0.

### Проверка Ansible

На bastion:

```bash
cd ~/ansible
ansible all -i inventory.ini -m ping
ansible-playbook -i inventory.ini site.yml --syntax-check
```

Все шесть узлов ответили `SUCCESS` / `pong`. Проверка синтаксиса общего playbook прошла успешно.

![Проверка Ansible после восстановления доступа к bastion](img/110_ansible_ping_after_bastion_ip_recovery.png)

[Первичная проверка Ansible](img/27_ansible_ping_all.png) · [Установка Nginx](img/28_nginx_ansible_playbook.png) · [HTTP-проверка веб-серверов](img/29_nginx_http_200.png)

## 6. Мониторинг Zabbix

### 6.1. Сервер мониторинга и агенты

На выделенной ВМ установлены Zabbix Server 8.0.0, PostgreSQL 16, Nginx и PHP 8.3 FPM. Zabbix Agent 2 установлен через Ansible на всех шести ВМ.

Для bastion используются активные проверки, позволяющие не открывать входящий порт агента 10050. Остальные узлы доступны для мониторинга по внутренней сети.

Роль `zabbix_server` проверяет наличие действующей базы данных и конфигурации. Если Zabbix уже настроен, роль сохраняет существующую базу и конфигурационные файлы, проверяя состояние сервисов. Повторный запуск роли на действующем сервере завершился без изменений и ошибок (`ok=7, changed=0, failed=0`).

![Все узлы доступны в Zabbix](img/43_zabbix_all_hosts_available.png)

[Установленные пакеты](img/77a_zabbix_installed_packages.png) · [Состояние сервисов](img/77b_zabbix_server_services_running.png) · [Версия Zabbix](img/77c_zabbix_server_version.png) · [Запуск роли Zabbix Server](img/78_ansible_zabbix_server_deploy.png) · [Установка агентов](img/37_zabbix_agents_ansible.png) · [Активные проверки bastion](img/41_zabbix_bastion_active.png)

### 6.2. Мониторинг ресурсов по методике USE

На дашборде `Netology Diploma Monitoring` собраны системные и прикладные метрики обоих веб-серверов.

| Ресурс | Utilization — использование | Saturation — насыщение | Errors — ошибки |
|---|---|---|---|
| CPU | Загрузка CPU, % | Load average за 5 минут (косвенный показатель нагрузки) | Отдельный счётчик ошибок CPU не настроен |
| RAM | Использование памяти, % | Отдельный показатель насыщения памяти не настроен | Отдельный показатель ошибок памяти не настроен |
| Диск | Занятое место корневой ФС, % | Средняя длина очереди диска vda | Отдельный счётчик ошибок I/O не настроен |
| Сеть | Входящий и исходящий трафик eth0 | Отдельный показатель насыщения сети не настроен | Ошибки приёма и передачи |
| Nginx | Активные соединения и HTTP-запросы в секунду | Показатели состояния соединений | Отброшенные соединения, результат HTTP-проверки |

Таким образом, реализованы основные метрики использования ресурсов и несколько метрик насыщения и ошибок. Полная матрица USE для каждого ресурса не реализована.

![Нагрузка CPU](img/88_zabbix_dashboard_cpu_load_average.png)

![Очередь диска](img/90_zabbix_dashboard_disk_saturation.png)

![Ошибки сетевых интерфейсов](img/92_zabbix_dashboard_network_errors.png)

### 6.3. Мониторинг Nginx и сайта

На обоих веб-серверах через Ansible настроен локальный endpoint `http://127.0.0.1:8080/stub_status`. Он не доступен извне и используется шаблоном `Nginx by Zabbix agent`.

Макросы шаблона: хост `127.0.0.1`, путь `stub_status`, порт `8080`.

Проверка:

```bash
ansible web -i inventory.ini -b -m shell -a "curl -fsS http://127.0.0.1:8080/stub_status"
```

Для проверки сайта создан веб-сценарий `Diploma website availability`, выполняющий HTTP-запрос к публичному адресу ALB раз в минуту. Ожидаемый код ответа — 200. На дашборде отображаются скорость загрузки страницы и номер неуспешного шага (0 означает отсутствие ошибки сценария).

![Метрики HTTP-запросов и отброшенных соединений](img/86_zabbix_dashboard_http_requests_and_dropped_connections.png)

![Мониторинг доступности сайта](img/44_zabbix_dashboard_http.png)

[Развёртывание stub_status](img/80_ansible_nginx_stub_status_deploy.png) · [Проверка endpoint и сайта](img/81_nginx_stub_status_and_website_check.png) · [Подключённые шаблоны](img/83_zabbix_nginx_templates_linked.png) · [Текущие HTTP-метрики](img/85_zabbix_nginx_http_requests_metrics.png)

### 6.4. Триггеры

Для обоих веб-серверов настроены следующие пороги:

- средняя загрузка CPU за 5 минут выше 80%;
- среднее использование оперативной памяти за 5 минут выше 80%;
- предупреждения для файловой системы: занятое место выше 80%, критический порог — 90%; дополнительные пороги свободных inode — 20% и 10%;
- недоступность сайта — неуспешный шаг HTTP-сценария, важность High.

Подтверждения:

- [Триггеры CPU/RAM web-1](img/45_zabbix_threshold_triggers_web1.png) и [web-2](img/46_zabbix_threshold_triggers_web2.png).
- [Триггеры диска web-1](img/93_zabbix_disk_space_triggers_web1.png) и [web-2](img/94_zabbix_disk_space_triggers_web2.png), [макросы порогов дисков](img/95_zabbix_disk_threshold_macros.png).
- [Триггер недоступности сайта](img/47_zabbix_http_unavailable_trigger.png).

Настройка хостов, шаблонов, веб-сценария, триггеров и дашборда выполнена в веб-интерфейсе Zabbix. Ansible автоматизирует установку и конфигурацию сервера и агентов, но не воссоздаёт автоматически все перечисленные объекты веб-интерфейса.

## 7. Централизованное логирование: Elasticsearch, Filebeat, Kibana

### 7.1. Развёртывание Elastic Stack

Из-за проблем с доступом к репозиторию пакетов Elastic использован Docker с официальными образами версии **8.19.26** для всех трёх компонентов.

- Elasticsearch развёрнут на отдельной ВМ без публичного IP, в режиме single-node.
- Kibana развёрнута на отдельной ВМ.
- Filebeat установлен на обоих веб-серверах.
- Docker-контейнеры имеют политику перезапуска `unless-stopped`.
- Данные Elasticsearch, Kibana и реестр Filebeat сохраняются в именованных Docker volumes.
- JVM heap Elasticsearch — 1 ГБ.
- Filebeat читает каталоги журналов Nginx через монтирование только для чтения.

![Запущенные контейнеры Elastic Stack](img/103_docker_containers_final_check.png)

[Установка Docker](img/53_ansible_docker_install.png) · [Роль Elasticsearch](img/56_ansible_elasticsearch_docker_deploy.png) · [Роль Kibana](img/63_ansible_kibana_docker_deploy.png) · [Роль Filebeat](img/67_ansible_filebeat_docker_deploy.png)

### 7.2. Сбор и обработка журналов

Filebeat использует модуль Nginx и отправляет журналы в Elasticsearch по внутреннему FQDN. Загружены ingest pipelines для access и error logs. Для определения сервера-источника добавлено поле `fields.web_server`, содержащее имя узла из Ansible inventory.

Источники журналов: `/var/log/nginx/access.log`, `/var/log/nginx/error.log` и `/var/log/nginx/error.log.1` для проверки обработки сохранённых записей ошибок.

В процессе настройки исправлен конфликт поля `server` со схемой ECS. После перехода на отдельное поле `fields.web_server` поступление документов с обоих серверов подтверждено. В одной из проверок Elasticsearch вернул 345 документов от web-1 и 523 от web-2, всего 868. События, отброшенные до исправления поля, не считались восстановленными.

![Журналы с обоих веб-серверов в Elasticsearch](img/70_filebeat_logs_from_both_web_servers.png)

Проверка количества документов:

```bash
ansible elasticsearch -i inventory.ini -m command -a "curl -fsS http://127.0.0.1:9200/filebeat-*/_count?pretty"
```

При двух последовательных итоговых запросах количество документов увеличилось с **13 573 до 13 622**, что подтверждает продолжающийся сбор событий.

![Итоговая проверка Elasticsearch и поступления журналов](img/104_elasticsearch_and_logs_final_check.png)

### 7.3. Просмотр журналов в Kibana

Создан Data View `Nginx Logs` с шаблоном `filebeat-*` и временным полем `@timestamp`. В Discover настроено сохранённое представление `Nginx Logs - Web Servers`.

Примеры KQL-фильтров:

```text
fields.web_server: "web-1.ru-central1.internal"
fields.web_server: "web-2.ru-central1.internal"
event.dataset: "nginx.error"
```

![Таблица журналов Nginx в Kibana](img/73_kibana_nginx_logs_table.png)

![Журналы ошибок Nginx](img/76_kibana_nginx_error_logs.png)

[Создание Data View](img/71_kibana_data_view_created.png) · [Все события в Discover](img/72_kibana_discover_nginx_logs.png) · [Фильтр web-1](img/74_kibana_filter_web1.png) · [Фильтр web-2](img/75_kibana_filter_web2.png)

Elasticsearch используется в одноузловой конфигурации. Возможный статус yellow связан с отсутствием второго узла для размещения реплик. Отказоустойчивый кластер Elasticsearch в данной работе не создавался.

## 8. Резервное копирование

В [terraform/snapshots.tf](terraform/snapshots.tf) описано расписание создания снимков загрузочных дисков всех ВМ.

| Параметр | Значение |
|---|---|
| Имя расписания | diplom-daily-backup |
| Статус | ACTIVE |
| CRON | `0 3 * * *` |
| Периодичность | Ежедневно в 03:00 UTC |
| Хранение автоматических снимков | 7 дней |
| Диски | 6 загрузочных дисков |

Проверка с помощью YC CLI:

```powershell
yc compute snapshot-schedule get diplom-daily-backup
yc compute snapshot-schedule list-disks diplom-daily-backup
yc compute snapshot list
```

![Расписание и подключённые диски](img/112_snapshot_schedule_all_disks_verified.png)

Перед изменением ВМ на непрерываемые дополнительно созданы шесть ручных снимков. Все они имеют статус READY.

![Ручные снимки всех шести дисков](img/98_manual_snapshots_before_final_update.png)

[План Terraform](img/49_terraform_snapshot_schedule_plan.png) · [Создание расписания](img/50_terraform_snapshot_schedule_apply.png) · [Статус ACTIVE](img/51_snapshot_schedule_active.png)

**17 декабря 2026 г.** в 03:00 UTC расписание автоматически создало шесть снимков загрузочных дисков виртуальных машин. Все шесть автоматических и шесть ранее созданных ручных снимков имеют статус READY.

После резервного копирования все виртуальные машины продолжили работу. Тестовое восстановление ВМ из снимков не выполнялось. Ручные снимки не относятся к автоматическому семидневному сроку хранения.

![Первое автоматическое резервное копирование](img/113_automatic_daily_snapshots_verified.png)

## 9. Тестирование отказоустойчивости сайта

Для проверки работы ALB поочерёдно остановлен Nginx на каждом из двух веб-серверов. После остановки проверялось состояние служб и HTTP-ответ сайта через публичный адрес балансировщика.

| Этап | web-1 | web-2 | HTTP через ALB |
|---|---|---|---|
| До испытания | active | active | 200 OK |
| Остановлен web-1 | inactive | active | 200 OK |
| Восстановление web-1 | active | active | — |
| Остановлен web-2 | active | inactive | 200 OK |
| Восстановление web-2 | active | active | — |

Пример проверки для web-1 на bastion:

```bash
cd ~/ansible
ansible web-1.ru-central1.internal -i inventory.ini -b -m command -a "systemctl stop nginx"
ansible web -i inventory.ini -b -m command -a "systemctl is-active nginx"
sleep 60
curl -I --connect-timeout 10 http://89.169.157.114/
ansible web-1.ru-central1.internal -i inventory.ini -b -m command -a "systemctl start nginx"
ansible web -i inventory.ini -b -m command -a "systemctl is-active nginx"
```

Для web-2 выполнено аналогичное испытание после восстановления первого сервера. Код возврата 3 и `inactive` при проверке намеренно остановленной службы — ожидаемый результат испытания.

![Сайт доступен при остановленном web-1](img/105_alb_failover_web1_stopped.png)

![Сайт доступен при остановленном web-2](img/107_alb_failover_web2_stopped.png)

После испытаний оба Nginx-сервера запущены.

[Восстановление web-1](img/106_web1_recovery_verified.png) · [Восстановление web-2](img/108_web2_recovery_verified.png)

**Результат:** при недоступности одного Nginx-сервера сайт отвечал HTTP 200 через оставшийся сервер. Проверена устойчивость к отказу отдельного веб-сервиса; отказ всей зоны, непрерывность обслуживания каждого запроса в момент переключения и отказоустойчивость отдельных систем мониторинга и логирования не тестировались.

## 10. Итоговые проверки и устранение проблем

### Непрерываемые виртуальные машины

В финальной конфигурации для всех ВМ установлено `preemptible = false`. Перед применением Terraform созданы ручные снимки.

```text
Plan: 0 to add, 6 to change, 0 to destroy.
Apply complete! Resources: 0 added, 6 changed, 0 destroyed.
```

[План изменения](img/97_terraform_nonpreemptible_plan.png) · [Применение](img/99_terraform_nonpreemptible_apply.png)

### Восстановление доступа к bastion

После незапланированной потери SSH-доступа проверены группа безопасности, состояние ВМ и доступность порта из внутренней сети. Доступ через новый публичный IP восстановлен после переназначения one-to-one NAT. Проверены службы SSH и подключение ключом. Временные правила входящего SSH удалены.

Точная первопричина отсутствия подключения по прежнему публичному адресу не установлена. Обновлён SSH-конфиг администратора; Ansible снова успешно подключился ко всем ВМ.

### Проверка соответствия Terraform

После изменения публичных адресов состояние Terraform синхронизировано с фактическими ресурсами через refresh-only. Повторный обычный план изменений не выявил.

```text
No changes. Your infrastructure matches the configuration.
```

![Итоговое соответствие Terraform](img/111_terraform_state_refresh_verified.png)

### Проверка состояния сервисов

На bastion выполнены:

```bash
cd ~/ansible
ansible all -i inventory.ini -m ping
ansible web -i inventory.ini -b -m command -a "systemctl is-active nginx"
ansible all -i inventory.ini -b -m command -a "systemctl is-active zabbix-agent2"
ansible zabbix -i inventory.ini -b -m command -a "systemctl is-active zabbix-server"
ansible 'elasticsearch:kibana:web' -i inventory.ini -b -m command -a "docker ps"
```

![Итоговая проверка Nginx и Zabbix](img/102_nginx_and_zabbix_final_check.png)

Nginx активен на двух ВМ, Zabbix Agent 2 — на шести, Zabbix Server — на выделенной ВМ. Оба Filebeat, Elasticsearch и Kibana запущены в Docker.

### Повторная проверка 17 декабря 2026 г.

Все шесть виртуальных машин доступны через Ansible. Nginx и Zabbix работают, контейнеры Elasticsearch, Kibana и Filebeat активны. Сайт через балансировщик возвращает HTTP 200.

Количество документов Filebeat в Elasticsearch достигло 102 633, что подтверждает продолжение сбора логов.

![Финальная проверка сервисов и логирования](img/114_final_services_and_logs_verified.png)

## 11. Порядок воспроизведения инфраструктуры

### 11.1. Подготовка рабочего места

Использованные инструменты: Terraform, YC CLI, Git, SSH и Ansible. Для облачного доступа необходимы собственные Yandex Cloud cloud/folder ID, сервисный аккаунт с достаточными правами и SSH-ключ. Рабочая станция в данной работе — Windows PowerShell, управляющий узел Ansible — Ubuntu на bastion.

```powershell
git clone https://github.com/ChernovPM/sys-diplom-zabbix.git
cd sys-diplom-zabbix\terraform
```

Настроить YC CLI на свой каталог. Проверить доступные зоны, квоты, параметры сети и переменные в `variables.tf`. При новом развёртывании использовать собственные значения IDs и доступный образ ОС.

Пример передачи чувствительных параметров через переменные среды, без записи в публичные файлы:

```powershell
$sa = yc iam service-account get terraform-sa --format json | ConvertFrom-Json
$env:TF_VAR_yc_token = yc iam create-token --impersonate-service-account-id $sa.id
$env:TF_VAR_ssh_public_key = (Get-Content "$HOME\.ssh\netology_diplom.pub" -Raw).Trim()
$MyIP = Invoke-RestMethod -Uri "https://api.ipify.org"
$env:TF_VAR_admin_cidr = "$MyIP/32"
```

Имя сервисного аккаунта и путь к публичному ключу следует заменить своими, если они отличаются.

```powershell
terraform init
terraform fmt -check
terraform validate
terraform plan
```

После проверки плана выполнить `terraform apply`. Команда создаёт облачные ресурсы, за использование которых начисляется плата. Получить адреса:

```powershell
terraform output
yc compute instance list
```

### 11.2. Доступ через bastion

Подключение к bastion выполняется по SSH с разрешённого IP. Для прямой работы с приватными ВМ с локального компьютера можно использовать SSH ProxyJump. Пример содержимого локального SSH-конфига (адрес bastion заменить актуальным):

```sshconfig
Host bastion
    HostName 62.84.124.125
    User ubuntu
    IdentityFile ~/.ssh/netology_diplom

Host web-1.ru-central1.internal web-2.ru-central1.internal elasticsearch.ru-central1.internal zabbix.ru-central1.internal kibana.ru-central1.internal
    User ubuntu
    IdentityFile ~/.ssh/netology_diplom
    ProxyJump bastion
```

Ansible в текущем проекте использует защищённый SSH-ключ на bastion по пути, указанному в `inventory.ini`. Для нового стенда необходимо отдельно подготовить ключ для управляющего узла: публичную часть разрешить на целевых ВМ, приватную хранить с правами 0600 и не помещать в Git.

[Внутренние FQDN](img/22_bastion_internal_dns.png) · [SSH через bastion](img/23_ssh_via_bastion.png)

### 11.3. Развёртывание программного обеспечения

На локальной рабочей станции из корня репозитория:

```powershell
scp -r .\ansible bastion:/home/ubuntu/
ssh bastion
```

На bastion:

```bash
sudo apt update
sudo apt install -y ansible
cd ~/ansible
ansible-galaxy collection install -r requirements.yml
ansible all -i inventory.ini -m ping
ansible-playbook -i inventory.ini site.yml --syntax-check
```

Для нового сервера Zabbix необходимо задать пароль базы PostgreSQL. В текущей роли пароль получается из переменной окружения `ZABBIX_DB_PASSWORD`. Использовать длинный уникальный пароль (не менее 12 символов; для данного шаблона удобно использовать случайную буквенно-цифровую строку). Не передавать пароль в Git, командных аргументах или скриншотах.

```bash
read -rsp 'Zabbix database password: ' ZABBIX_DB_PASSWORD
echo
export ZABBIX_DB_PASSWORD
ansible-playbook -i inventory.ini site.yml
unset ZABBIX_DB_PASSWORD
```

На действующем сервере роль пропускает первичную установку Zabbix и сохраняет существующую базу. При воспроизведении на чистой ВМ потребуется проверить первичную установку и вручную создать объекты мониторинга, перечисленные в разделе 6. Сменить начальные учётные данные веб-интерфейса и создать отдельную учётную запись с необходимыми правами для проверки.

В Kibana создать Data View и сохранённое представление согласно разделу 7. Сбор журналов начинается автоматически после запуска Filebeat.

Состояние уже созданного стенда и отдельных ролей фактически проверено, но полное развёртывание итогового `site.yml` на шести новых пустых ВМ отдельно не тестировалось.

## 12. Вывод

В ходе дипломной работы создана и проверена инфраструктура из шести виртуальных машин, размещённых в трёх зонах доступности Yandex Cloud. Реализованы:

- создание сети, ВМ, групп безопасности, балансировщика и расписания резервного копирования через Terraform;
- администрирование через bastion и автоматизация установки сервисов через Ansible;
- работа двух Nginx-серверов за Application Load Balancer;
- мониторинг всех узлов, состояния веб-серверов и HTTP-доступности сайта в Zabbix;
- централизованный сбор access и error logs с обоих веб-серверов через Filebeat, Elasticsearch и Kibana;
- шесть ручных и шесть автоматических снимков в статусе READY, ежедневное резервное копирование всех шести дисков;
- подтверждение доступности сайта при поочерёдной остановке каждого веб-сервера.

По итогам проверки оба веб-сервера восстановлены и работают, агенты мониторинга активны, журналы продолжают поступать в Elasticsearch. Итоговый Terraform plan не обнаружил расхождений между конфигурацией и облачными ресурсами.

Оставшиеся ограничения учебного стенда: тестовое восстановление из снимков, полная матрица USE, автоматизация объектов Zabbix и Kibana, TLS и аутентификация Elastic Stack, а также отказоустойчивость самих систем мониторинга и логирования.

## 13. Материалы проекта

- [Конфигурация Terraform](terraform/)
- [Playbooks и роли Ansible](ansible/)
- [Скриншоты этапов выполнения и результатов проверок](img/)
- [Репозиторий проекта на GitHub](https://github.com/ChernovPM/sys-diplom-zabbix)

В репозиторий не должны попадать IAM-токены, приватные SSH-ключи, пароли, Terraform state, сохранённые планы и временные файлы восстановления. Для исключения таких файлов настроен `.gitignore`.
