# Blue-Green Deployment: Jenkins + Ansible + Docker + Nginx

Учебный проект демонстрирует обновление Node.js-приложения по стратегии **Blue-Green Deployment**. Пользовательские запросы поступают в Nginx, который проксирует их в одно из двух независимых Docker-окружений. Новая версия запускается в неактивном окружении и получает трафик только после успешных проверок.

## 1. Архитектура

```text
                         HTTP :80
                            |
                         [ Nginx ]
                            |
               proxy_pass на активный цвет
                     /             \
             BLUE :3001           GREEN :3002
             app-blue             app-green
             Node.js              Node.js
```

| Компонент | Назначение |
|---|---|
| Jenkins | Получает исходный код из Git, принимает параметры релиза и запускает Ansible |
| Ansible | Собирает образ, разворачивает неактивный контейнер, проверяет его и переключает Nginx |
| Docker | Запускает независимые контейнеры Blue и Green |
| Nginx | Принимает пользовательские запросы на порту `80` и направляет их в активное окружение |
| `active_color.txt` | Хранит подтверждённый активный цвет на сервере |

Порты и состояние:

- BLUE: `127.0.0.1:3001` → порт приложения `3000` в контейнере `app-blue`.
- GREEN: `127.0.0.1:3002` → порт приложения `3000` в контейнере `app-green`.
- Nginx: `http://127.0.0.1:80/`.
- Постоянный файл состояния: `active_color.txt`.

Приложение возвращает текстовую страницу с цветом и версией. Endpoint `/health` возвращает JSON с полями `status`, `version` и `color`.

## 2. Структура репозитория

```text
blue-green-bg/
├── app/
│   ├── Dockerfile
│   └── server.js
├── ansible/
│   ├── deploy.yml
│   ├── inventory.ini
│   └── templates/
│       └── nginx-blue-green.conf.j2
├── jenkins/
│   └── Jenkinsfile
├── scripts/
│   ├── generate-nginx-conf.sh
│   ├── start-infra.sh
│   ├── status.sh
│   └── watch-availability.sh
└── README.md
```

## 3. Требования к серверу

Рекомендуется один Linux-сервер (например, Ubuntu/Debian), на котором одновременно работают Jenkins agent, Docker, Nginx и Ansible. В текущей конфигурации Ansible использует `ansible_connection=local`, поэтому Jenkins Pipeline и Docker/Nginx должны находиться на одном хосте.

Необходимы:

- Git;
- Docker Engine и запущенный Docker daemon;
- Nginx;
- Python 3 и Ansible;
- Jenkins с установленной поддержкой Pipeline и Git/SCM;
- доступность TCP-портов `80`, `3001` и `3002` на сервере (порты `3001`/`3002` не требуется публиковать наружу, если они нужны только локально).

Проверить инструменты:

```bash
git --version
docker --version
docker info
nginx -v
ansible --version
```

Установи Docker, Nginx, Ansible и Jenkins подходящими для своего дистрибутива способами. Убедись, что Docker daemon и Nginx запущены:

```bash
sudo systemctl enable --now docker
sudo systemctl enable --now nginx
```

### Права пользователя Jenkins

Пользователь, от имени которого работает Jenkins agent, должен:

1. иметь доступ к Docker daemon (обычно через группу `docker`);
2. иметь возможность выполнять Ansible playbook с `become: true` без интерактивного запроса пароля;
3. иметь доступ к `git`, `docker`, `curl`, `ansible-playbook`.

Пример добавления пользователя `jenkins` в группу Docker:

```bash
sudo usermod -aG docker jenkins
sudo systemctl restart jenkins
```

Имя пользователя может отличаться — проверь его в настройках Jenkins agent. После изменения групп необходимо перезапустить agent/службу или заново открыть сессию. Членство в группе `docker` фактически предоставляет широкие привилегии уровня root, поэтому выдавай его только доверенным пользователям.

Ansible использует `become: true`, а Pipeline не передаёт пароль sudo. Поэтому настрой для пользователя Jenkins разрешённый администраторами `sudo` без пароля для необходимых административных операций.  После настройки проверь от имени Jenkins-пользователя:

```bash
sudo -n true
```

Команда должна завершиться с кодом `0` и не запрашивать пароль. Если это не так, исправь sudoers-политику до запуска Pipeline.

## 4. Получение проекта

Клонируй репозиторий на сервер или используй уже существующий Git-репозиторий:

```bash
git clone <URL_ТВОЕГО_РЕПОЗИТОРИЯ> blue-green-bg
cd blue-green-bg
```

Если проект уже клонирован, перейди в его корневой каталог и проверь, что актуальные файлы закоммичены и отправлены в ту ветку, которую использует Jenkins:

```bash
git status
git branch --show-current
```

Jenkins выполняет `checkout scm`, поэтому он получает `Jenkinsfile`, Ansible playbook, шаблоны и Dockerfile из SCM. Изменения только в локальной папке сервера не попадут в Pipeline, пока они не закоммичены и не отправлены в выбранную ветку.

## 5. Проверка и подготовка Nginx

В этой версии playbook для Debian/Ubuntu выбирает конфигурацию:

- файл: `/etc/nginx/sites-available/blue-green`;
- активная ссылка: `/etc/nginx/sites-enabled/blue-green`.

**Важно: должен быть только один активный виртуальный сервер Nginx, обслуживающий этот Blue-Green endpoint.** 

Проверить загруженные конфигурации:

```bash
sudo nginx -T 2>&1 | grep -E 'configuration file /etc/nginx/(conf.d|sites-enabled)|conflicting server name'
```



## 6. Первичная инициализация инфраструктуры

Выполняется **один раз** из корня проекта. Скрипт проверяет наличие Docker и Nginx, собирает базовый образ приложения `1.0.0`, запускает оба контейнера, проверяет их `/health`, записывает начальное состояние `blue` и настраивает Nginx на BLUE.

```bash
chmod +x scripts/*.sh
./scripts/start-infra.sh
```

Для первого запуска ожидается:

- `app-blue` работает на `3001`;
- `app-green` работает на `3002`;
- оба контейнера отвечают на `/health`;
- `active_color.txt` содержит `blue`;
- Nginx проксирует запросы на BLUE.



Проверка:

```bash
STATE_FILE=/var/lib/blue-green-bg/active_color.txt ./scripts/status.sh
curl -i http://127.0.0.1/
curl -i http://127.0.0.1/health
curl -i http://127.0.0.1:3001/health
curl -i http://127.0.0.1:3002/health
cat active_color.txt
```

Ожидаемый начальный результат: главная страница и публичный `/health` показывают `blue`, версию `1.0.0`; оба прямых health endpoint доступны.

**Не запускай `start-infra.sh` при каждом релизе.** Для последующих версий используй Jenkins Pipeline.

## 7. Настройка Jenkins Pipeline

1. Создай в Jenkins новое задание типа **Pipeline**.
2. В разделе Pipeline выбери **Pipeline script from SCM**.
3. Укажи Git-репозиторий проекта и ветку, в которую отправлены актуальные файлы.
4. Установи **Script Path**:

   ```text
   jenkins/Jenkinsfile
   ```

6. Сохрани задание и запусти сборку.

Jenkins agent должен выполнять Pipeline на том же Linux-хосте, где расположены Docker и Nginx. Если Jenkins работает в отдельном контейнере или на другом сервере, текущий inventory с `ansible_connection=local` не подходит без адаптации: потребуется настроить удалённое SSH-подключение Ansible и доступ к Docker/Nginx на целевом узле.

### Параметры сборки

| Параметр | Значения | Назначение |
|---|---|---|
| `APP_VERSION` | например, `1.0.1` | Версия приложения для нового релиза |
| `TARGET_COLOR` | `auto`, `blue`, `green` | Целевое окружение; `auto` выбирает цвет, противоположный активному |
| `FORCE_FAIL` | `false`, `true` | Тестовая ошибка до переключения Nginx |

Для обычного обновления используй `TARGET_COLOR=auto` и `FORCE_FAIL=false`.

## 8. Как выполняется деплой

При запуске Pipeline выполняются следующие шаги:

1. Jenkins получает исходный код из SCM (`checkout scm`).
2. Проверяет формат `APP_VERSION` и читает `active_color.txt`.
3. Выбирает неактивный цвет. Если активен BLUE, целевым становится GREEN, и наоборот.
4. Ansible проверяет работоспособность текущего активного контейнера.
5. Docker image собирается из каталога `app` текущего Jenkins workspace, а не из старой фиксированной копии проекта на сервере.
6. Предыдущий контейнер только целевого (неактивного) цвета удаляется, затем запускается новая версия.
7. Ansible ожидает успешный `/health` и проверяет, что ответ содержит именно ожидаемые `version` и `color`.
8. При `FORCE_FAIL=true` или неуспешном health check переключение не выполняется; старый активный контейнер продолжает обслуживать запросы.
9. Ansible генерирует конфигурацию Nginx для нового порта, выполняет `nginx -t`, делает graceful reload и проверяет публичный `http://127.0.0.1/health`.
10. Только после подтверждения новой версии через Nginx обновляется файл активного состояния.
11. Если переключение Nginx или проверка публичного endpoint завершается ошибкой, playbook восстанавливает предыдущую конфигурацию Nginx и не фиксирует новый активный цвет.

Таким образом, активный контейнер не заменяется во время подготовки новой версии. Переключение выполняется после готовности неактивного окружения.

## 9. Воспроизведение демонстрации

### 9.1. Успешный релиз BLUE → GREEN

Запусти Jenkins с параметрами:

```text
APP_VERSION = 1.0.1
TARGET_COLOR = auto
FORCE_FAIL = false
```

Если до запуска активен BLUE, Pipeline должен развернуть `app-green` и переключить Nginx на порт `3002`.

Проверь результат на сервере:

```bash
curl -i http://127.0.0.1/
curl -fsS http://127.0.0.1/health
cat active_color.txt
```

Ожидается ответ `green`, версия `1.0.1`, а в файле состояния — `green`.

### 9.2. Демонстрация доступности во время обновления

Открой отдельный терминал на сервере до запуска следующей сборки:

```bash
./scripts/watch-availability.sh
```

Скрипт опрашивает публичный `/health` каждые `0.3` секунды и выводит время, статус и JSON-ответ. Пока Jenkins собирает и проверяет новую версию, запросы должны обслуживаться текущим активным окружением. После переключения ответы должны показывать новую версию и цвет. Останови наблюдение сочетанием `Ctrl+C`.



### 9.3. Обратное переключение GREEN → BLUE

Запусти следующую сборку:

```text
APP_VERSION = 1.0.2
TARGET_COLOR = auto
FORCE_FAIL = false
```

Так как активен GREEN, новый релиз должен развернуться в BLUE. После успеха публичный endpoint должен возвращать `blue`, версию `1.0.2`, а файл состояния — `blue`.

### 9.4. Проверка неудачного релиза

Запусти сборку с новой версией и параметрами:

```text
APP_VERSION = 1.0.3
TARGET_COLOR = auto
FORCE_FAIL = true
```

`FORCE_FAIL` имитирует ошибку до переключения трафика. Pipeline должен завершиться неуспешно, а Nginx и `active_color.txt` должны остаться на ранее активной версии. Проверить:

```bash
curl -fsS http://127.0.0.1/health
cat active_color.txt
```

## 10. Диагностика

### Состояние контейнеров и приложения

```bash
docker ps -a --filter name=app-
docker logs --tail 100 app-blue
docker logs --tail 100 app-green
curl -i http://127.0.0.1:3001/health
curl -i http://127.0.0.1:3002/health
```

### Состояние Nginx

```bash
sudo nginx -t
sudo nginx -T
sudo systemctl status nginx --no-pager
sudo journalctl -u nginx -n 100 --no-pager
```



### Файл активного состояния

```bash
sudo ls -l active_color.txt
sudo cat active_color.txt
```

В файле должно быть ровно одно из значений: `blue` или `green`. Не меняй его вручную наугад: значение должно соответствовать реально работающему маршруту Nginx и приложению.