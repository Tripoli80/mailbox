#!/usr/bin/env bash
# One-time server configuration, applied after the initial setup (see README).
# Needs STALWART_URL and admin credentials in the environment.
set -euo pipefail
sw() { stalwart-cli "$@"; }
ids() { sw query "$1" --json | python3 -c 'import json,sys
for l in sys.stdin: print(json.loads(l)["id"])'; }

# TLS certificate issued by certbot on the host
sw create Certificate --json '{"certificate":{"@type":"File","filePath":"/certs/fullchain.pem"},"privateKey":{"@type":"File","filePath":"/certs/privkey.pem"}}'
sw update SystemSettings --field "defaultCertificateId=$(ids Certificate | head -1)"

# Behind nginx: take the client address from X-Forwarded-For, otherwise bans would hit the proxy
sw update Http --field clientIpSource=xForwardedFor --field forwardedHops=1 --field redirectRoot=/webmail/

# DNS is managed by hand, so DKIM keys must not rotate on their own
sw update Domain "$(ids Domain | head -1)" --field 'dkimManagement={"@type":"Manual"}'

# Brute force: 15 failed logins per hour bans the address for a day
sw update Security --field 'authBanRate={"count":15,"period":3600000}' --field authBanPeriod=86400000 \
  --field abuseBanPeriod=86400000 --field scanBanPeriod=86400000 --field loiterBanPeriod=3600000

# Outgoing limits for authenticated users
sw create MtaInboundThrottle --json '{"description":"Per-user hourly send limit","enable":true,"key":{"authenticatedAs":true},"match":{"match":{},"else":"!is_empty(authenticated_as)"},"rate":{"count":100,"period":3600000}}'
sw create MtaInboundThrottle --json '{"description":"Per-user daily send limit","enable":true,"key":{"authenticatedAs":true},"match":{"match":{},"else":"!is_empty(authenticated_as)"},"rate":{"count":500,"period":86400000}}'
sw update MtaStageRcpt --field 'maxRecipients={"match":{},"else":"50"}'

# The stock "25 per hour" rule counts per sender *domain* and recipient, which would cap all of gmail.com together
id=$(sw query MtaInboundThrottle --json | grep 'to recipient' | grep -o '"id":"[a-z0-9]*' | cut -d'"' -f4)
sw update MtaInboundThrottle "$id" --field 'key={"sender":true,"rcpt":true}'

# Webmail: Bulwark Lite served by Stalwart itself
sw create Application --field description='Bulwark Webmail' \
  --field resourceUrl='https://github.com/bulwarkmail/webmail/releases/download/1.23.0/bulwark-lite-stalwart.zip' \
  --field 'urlPrefix={"/webmail":true}'
sw create Action/UpdateApps
