# Почтовый сервер

Stalwart 1.3.1 + Bulwark Lite 1.23.0 (веб-почта внутри Stalwart) в Docker Compose.
Каталог на сервере — `/opt/mail`. Может стоять рядом с другими сайтами на том же nginx.

В проекте вместо настоящего домена везде `example.com`. Перед развёртыванием подставьте свой:

```bash
./render.sh mydomain.com     # готовые файлы появятся в build/ (в git не попадают)
```

Дальше берите `server/` и `scripts/` из `build/`.

| Что | Адрес |
|---|---|
| Админка | https://mail.example.com/admin |
| Веб-почта | https://mail.example.com/webmail/ |
| Свой аккаунт (пароль, 2FA, пароли приложений) | https://mail.example.com/account |

## Настройки почтовых клиентов

Логин — полный адрес. Thunderbird и Outlook определяют настройки сами.

| Протокол | Сервер | Порт | Шифрование |
|---|---|---|---|
| IMAP | mail.example.com | 993 | SSL/TLS |
| POP3 | mail.example.com | 995 | SSL/TLS |
| SMTP | mail.example.com | 465 | SSL/TLS |

Только шифрованные соединения: 587 и 4190 закрыты, на порту 25 (обмен между серверами) письмо без
STARTTLS отклоняется, исходящие тоже уходят только по TLS (`scripts/require-tls.sh`). Фильтры
настраиваются в веб-почте.

Учётке с включённой 2FA для почтового клиента нужен **пароль приложения** (создаётся в `/account`):
обычный пароль по IMAP/SMTP для неё не принимается.

## Где что лежит

| В репозитории | На сервере |
|---|---|
| `server/docker-compose.yml` | `/opt/mail/docker-compose.yml` |
| `server/scripts/` | `/opt/mail/scripts/` |
| `server/nginx/mail.example.com.conf` | `/etc/nginx/sites-available/zz-mail.example.com.conf` |
| `server/mail-backup.{service,timer}` | `/etc/systemd/system/` |
| `scripts/` (DNS, тесты) | запускаются локально |
| `deploy/` (не в git) | локальные пароли и ключи |

Секреты на сервере (только root): `/opt/mail/{admin,api,backup}.env`, `test-users.txt`.
Данные: `/opt/mail/data`. Файл `zz-…` в nginx назван так намеренно: иначе он стал бы сайтом по умолчанию вместо уже работающего.

## Развёртывание с нуля

1. DNS: `A mail.<домен> → IP` и `CNAME autoconfig / autodiscover / mta-sts → mail.<домен>` (без прокси Cloudflare).
2. На сервере: Docker, nginx, certbot, restic. В `ufw` открыты только SSH и 80/443; почтовые порты публикует Docker.
3. Скопировать `server/` в `/opt/mail`, затем:
   ```bash
   cd /opt/mail && mkdir -p data/etc data/lib certs && chown -R 2000:2000 data certs
   umask 077; echo "STALWART_RECOVERY_ADMIN=admin:$(openssl rand -hex 24)" > stalwart.env
   docker compose up -d
   ```
4. Сертификат: положить `server/nginx/http-only.conf` как `zz-mail.<домен>.conf`, `nginx -t && systemctl reload nginx`, затем
   ```bash
   certbot certonly --webroot -w /var/www/html --cert-name mail.example.com \
     -d mail.example.com -d autoconfig.example.com -d autodiscover.example.com -d mta-sts.example.com
   install -m755 scripts/cert-deploy-hook.sh /etc/letsencrypt/renewal-hooks/deploy/mail-stalwart
   RENEWED_LINEAGE=/etc/letsencrypt/live/mail.example.com scripts/cert-deploy-hook.sh
   ```
5. Первичная настройка (`stalwart-cli` 2.x, `STALWART_URL=http://127.0.0.1:8080`, логин `admin` и пароль из `stalwart.env`):
   ```bash
   stalwart-cli update Bootstrap --field requestTlsCertificate=false \
     --field 'tracer={"@type":"Stdout","enable":true,"level":"info"}'
   ```
   Команда один раз выводит пароль `admin@<домен>` — записать в `admin.env`
   (`ADMIN_USER=…`, `ADMIN_PASSWORD=…`), затем `docker restart mail-stalwart`.
6. С `STALWART_USER/PASSWORD` из `admin.env`: `scripts/configure.sh` (один раз), `docker restart mail-stalwart`.
   После шага 8: `scripts/require-tls.sh`.
7. Заменить nginx-конфиг на `mail.example.com.conf`, `nginx -t && systemctl reload nginx`.
8. `scripts/secure-admin.py` — API-ключ и новый пароль админа. Очистить `stalwart.env` (`: > stalwart.env`),
   `docker compose up -d --force-recreate`.
9. DNS домена (раздел ниже), `backup.env`, таймер бэкапа, тесты.

## Обновление

1. `systemctl start mail-backup` — свежая копия.
2. Прочитать release notes Stalwart и Bulwark.
3. Stalwart: поменять тег в `docker-compose.yml`, `docker compose pull && docker compose up -d`.
4. Веб-почта: в админке *Settings → Web Applications* поменять URL релиза Bulwark, затем *Actions → Update applications*.
5. `python3 scripts/smoke-test.py deploy/mailbox-credentials.txt` (локально порт 25 может быть закрыт провайдером —
   тогда тот же тест запустить на сервере).

## Ящики, алиасы, квоты

Через админку (*Accounts*) или на сервере через API:

```bash
M=/opt/mail/scripts/mail-user.sh
$M add ivan@example.com --name "Ivan Petrov" --quota-gb 5   # пароль выведется один раз
$M password ivan@example.com
$M quota ivan@example.com 10
$M alias ivan@example.com info@example.com
$M block ivan@example.com        # нет входа и отправки; письма принимаются и сохраняются
$M unblock ivan@example.com
$M list
```

**Переадресация.** Пользователь настраивает фильтром в веб-почте или клиенте (Sieve):

```
require ["copy"];
redirect :copy "other@example.com";   # без :copy — без копии в своём ящике
```

Внешняя переадресация чужих писем может не проходить SPF у получателя — надёжнее оставлять копию у себя.

**API.** JMAP на `/jmap`; ключ скриптов (`api.env`) принимается только с самого сервера.
Для внешней интеграции создайте отдельный ключ с ограничением по IP. Обёртка: `stalwart-cli`
(`. /opt/mail/scripts/lib.sh; stalwart-cli describe`).

`postmaster@`, `abuse@` и `info@` приходят в ящик `admin@example.com`.

## Служебные адреса

| Адрес | Отправка | Входящие |
|---|---|---|
| `noreply@example.com` | SMTP своей учёткой | отклоняются при приёме (`550`, отправитель получает отбойник) |
| `info@example.com` | SMTP своей учёткой | пересылаются на `admin@example.com`, копия не хранится |

Отбойник: `server/sieve/reject-noreply.sieve` +
`scripts/noreply-reject.sh` (один раз). Пересылка: Sieve-скрипт `forward-to-admin` в учётке `info@`
(ManageSieve или фильтры веб-почты под `info@`).

Ответ из ящика админа уходит с `admin@`. Чтобы ответить от `info@`, добавьте эту учётку
в веб-почту или почтовый клиент.

## Новый домен

1. На сервере: `/opt/mail/scripts/mail-user.sh add-domain example.com > /tmp/zone.txt`
   (создаёт домен, ключи DKIM, отключает их авторотацию).
2. Локально: `scp` файл и `TOKEN=… scripts/publish-dns.py example.com zone.txt`
   (домен в Cloudflare; иначе внести записи из файла вручную). Существующие записи не перезаписываются —
   старые MX/SPF нужно заменить руками.
3. Если у домена уже есть другие отправители (CRM, рассылки), добавить их в SPF и DKIM **до** включения `-all`.
4. Ящики: `mail-user.sh add user@example.com`.

Новому домену не нужен свой сертификат: его MX указывает на `mail.example.com`.

## DNS

| Запись | Значение |
|---|---|
| `mail.example.com A` | IP сервера |
| `example.com MX` | 10 mail.example.com |
| `example.com TXT` | `v=spf1 mx -all` |
| `mail.example.com TXT` | `v=spf1 a -all` |
| `<селектор>._domainkey TXT` | DKIM |
| `_dmarc TXT` | `v=DMARC1; p=quarantine; rua=mailto:postmaster@example.com` |
| `_mta-sts`, `_smtp._tls TXT`, SRV, CNAME | автонастройка и отчёты TLS |
| PTR для IP сервера | **mail.example.com** — задаётся в панели хостера (*Reverse DNS*) |

AAAA нет намеренно: почта работает только по IPv4, чтобы не заводить отдельный PTR и репутацию для IPv6.
MTA-STS в режиме `enforce`. При изменении политики обновить `id` в TXT `_mta-sts`.

## Защита

- Релей только для авторизованных; отправитель обязан совпадать с учёткой; вход и почта только по TLS.
- 15 неудачных входов за час — адрес блокируется на сутки (снять: админка → *Blocked IPs*).
- Отправка: 100 писем/час и 500/сутки на пользователя, 50 получателей и 10 писем за SMTP-сессию.
- Приём: 25 писем/час от одного отправителя одному получателю.
- Антиспам Stalwart с DNSBL.

**2FA — по желанию, для любой учётки.** Включить: `/account` → раздел пароля → *Set up TOTP*,
отсканировать QR, ввести 6 цифр. Там же отключается. Для админа рекомендуется: без неё
управление всем сервером защищено одним паролем.

## Резервное копирование и восстановление

Каждую ночь в 03:15: `restic` (шифрование) → S3-совместимое хранилище, хранится 14 дневных, 8 недельных, 6 месячных.
На время копирования каталога Stalwart останавливается на несколько секунд.

Настройки — в `/opt/mail/backup.env` (права `600`):

```
RESTIC_REPOSITORY=s3:https://<endpoint>/<bucket>/<каталог>
AWS_ACCESS_KEY_ID=...
AWS_SECRET_ACCESS_KEY=...
AWS_DEFAULT_REGION=auto
RESTIC_PASSWORD=...
```

Без `RESTIC_PASSWORD` копии не расшифровать — храните его отдельно от сервера.

```bash
systemctl start mail-backup; journalctl -u mail-backup -n 20   # копия сейчас
cd /opt/mail; set -a; . ./backup.env; set +a
restic snapshots
scripts/restore.sh latest     # старые данные остаются в data.before-restore-*
```

На новом сервере: установить Docker и restic, восстановить `backup.env` (ключи хранилища и пароль), затем
`restic restore latest --target /tmp/r` — в копии лежат данные, compose, скрипты, nginx-конфиг и `.env`.

## Диагностика доставки

| Проверить | Команда |
|---|---|
| Лог сервера | `docker logs --since 1h mail-stalwart \| grep user@example.com` |
| Очередь | админка → *Queue*; `stalwart-cli query QueuedMessage` |
| DNS | `dig +short MX example.com`, `dig +short TXT _dmarc.example.com` |
| Оценка письма | https://www.mail-tester.com (цель — 10/10) |
| SPF/DKIM отчётом | письмо на `check-auth@verifier.port25.com` |
| Репутация IP | https://mxtoolbox.com/blacklists.aspx |
| Все проверки сразу | `python3 scripts/smoke-test.py <файл с паролями>` |

Частое: `550` от получателя — читать текст ответа в логе (репутация IP или политика);
письма не приходят — проверить, что порт 25 открыт снаружи; после смены DKIM-ключа — обновить TXT.
Сертификат: `certbot renew --dry-run`; после продления хук сам перезапускает Stalwart.

## Что не входит

Отдельные администраторы для клиентских организаций — это Enterprise-лицензия Stalwart.
