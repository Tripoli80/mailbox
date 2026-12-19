#!/bin/sh
# certbot deploy hook: hand the renewed mail certificate to Stalwart.
set -eu
[ "${RENEWED_LINEAGE:-}" = /etc/letsencrypt/live/mail.example.com ] || exit 0
install -o 2000 -g 2000 -m 0644 "$RENEWED_LINEAGE/fullchain.pem" /opt/mail/certs/fullchain.pem
install -o 2000 -g 2000 -m 0600 "$RENEWED_LINEAGE/privkey.pem"   /opt/mail/certs/privkey.pem
# A restart takes a few seconds; sending servers retry, mail clients reconnect.
docker ps -q --filter name='^mail-stalwart$' | grep -q . && docker restart mail-stalwart >/dev/null
