#!/usr/bin/env bash
# Refuse mail addressed to noreply@example.com during the SMTP dialogue (the account can still send).
set -euo pipefail
. /opt/mail/scripts/lib.sh
python3 - <<'PY' | stalwart-cli create SieveSystemScript --stdin
import json
print(json.dumps({"name": "reject-noreply", "isActive": True, "description": "noreply is not read",
                  "contents": open("/opt/mail/sieve/reject-noreply.sieve").read()}))
PY
stalwart-cli update MtaStageRcpt --field "script={\"match\":{\"0\":{\"if\":\"rcpt == 'noreply@example.com'\",\"then\":\"'reject-noreply'\"}},\"else\":\"false\"}"
docker restart mail-stalwart >/dev/null
wait_stalwart
