#!/usr/bin/env bash
# Restore mail data from the backup.   restore.sh [snapshot-id|latest]
# The current data directory is kept aside as data.before-restore-<time>.
set -euo pipefail
umask 077
cd /opt/mail
set -a; . ./backup.env; set +a
TMP=$(mktemp -d /opt/mail/restore.XXXXXX)
restic restore "${1:-latest}" --host mail.example.com --tag mail --target "$TMP"
test -d "$TMP/opt/mail/backup-staging/data/lib"
docker compose stop
[ -d data ] && mv data "data.before-restore-$(date +%Y%m%d%H%M%S)"
mv "$TMP/opt/mail/backup-staging/data" data
rm -rf "$TMP"
docker compose up -d
echo "restored; check: docker logs mail-stalwart"
