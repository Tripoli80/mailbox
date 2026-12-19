#!/usr/bin/env bash
# Nightly encrypted backup of the mail server to S3-compatible storage (restic). Settings in /opt/mail/backup.env.
# Stalwart is stopped only while its data directory is copied (seconds); sending servers retry.
set -euo pipefail
umask 077
cd /opt/mail
set -a; . ./backup.env; set +a
export RESTIC_CACHE_DIR=/opt/mail/.restic-cache

exec 9>/run/mail-backup.lock
flock -n 9 || { echo "backup already running" >&2; exit 1; }

STAGE=/opt/mail/backup-staging
rm -rf "$STAGE"; mkdir -p "$STAGE"
trap 'docker start mail-stalwart >/dev/null 2>&1 || true; rm -rf "$STAGE"' EXIT
docker stop -t 30 mail-stalwart >/dev/null
cp -a data "$STAGE/data"
docker start mail-stalwart >/dev/null
cp -a docker-compose.yml scripts admin.env api.env "$STAGE/"
cp /etc/nginx/sites-available/zz-mail.example.com.conf "$STAGE/nginx.conf"

restic snapshots >/dev/null 2>&1 || restic init
restic backup --quiet --host mail.example.com --tag mail "$STAGE"
restic forget --quiet --host mail.example.com --tag mail --keep-daily 14 --keep-weekly 8 --keep-monthly 6 --prune
echo "backup finished"
