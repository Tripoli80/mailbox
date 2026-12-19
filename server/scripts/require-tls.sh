#!/usr/bin/env bash
# No unencrypted mail in either direction. Run once after configure.sh.
set -euo pipefail
. /opt/mail/scripts/lib.sh
ids() { stalwart-cli query "$1" --json | grep -o '"id":"[a-z0-9]*' | cut -d'"' -f4; }

# inbound: refuse MAIL FROM on port 25 before STARTTLS
python3 - <<'PY' | stalwart-cli create SieveSystemScript --stdin
import json
print(json.dumps({"name": "require-tls", "isActive": True, "description": "refuse unencrypted mail",
                  "contents": open("/opt/mail/sieve/require-tls.sieve").read()}))
PY
stalwart-cli update MtaStageMail --field 'script={"match":{"0":{"if":"!is_tls","then":"'"'"'require-tls'"'"'"}},"else":"false"}'
# outbound: never fall back to plain text
for id in $(ids MtaTlsStrategy); do stalwart-cli update MtaTlsStrategy "$id" --field startTls=require; done
# tell other servers to insist on TLS too
stalwart-cli update MtaSts --field mode=enforce
docker restart mail-stalwart >/dev/null
wait_stalwart
