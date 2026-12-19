#!/usr/bin/env python3
"""Manage mailboxes through the Stalwart management API (stalwart-cli).

  mail-user.sh list
  mail-user.sh add USER@DOMAIN [--quota-gb N] [--name "Full Name"]   prints a generated password
  mail-user.sh password USER@DOMAIN          new generated password
  mail-user.sh quota USER@DOMAIN GB
  mail-user.sh alias USER@DOMAIN ALIAS@DOMAIN
  mail-user.sh block USER@DOMAIN | unblock USER@DOMAIN
  mail-user.sh add-domain DOMAIN             creates the domain and prints its DNS records
"""
import json, os, secrets, subprocess, sys

ENV = dict(os.environ, STALWART_URL="http://127.0.0.1:8080", NO_COLOR="1")
with open("/opt/mail/api.env") as f:
    ENV["STALWART_TOKEN"] = dict(l.strip().split("=", 1) for l in f if "=" in l)["API_KEY"]

# Blocking = the account loses the permission to sign in and to send; mail is still delivered and kept.
BLOCK = {"@type": "Merge", "enabledPermissions": {},
         "disabledPermissions": {"authenticate": True, "emailSend": True}}


def sw(*args):
    p = subprocess.run(["stalwart-cli", *args], env=ENV, capture_output=True, text=True)
    if p.returncode:
        sys.exit(p.stderr.strip() or p.stdout.strip())
    return p.stdout


def rows(obj):
    return [json.loads(l) for l in sw("query", obj, "--json").splitlines() if l.strip()]


def get(obj, oid):
    return json.loads(sw("get", obj, oid, "--json"))


def domain_id(name, required=True):
    for d in rows("Domain"):
        if d["name"] == name:
            return d["id"]
    if required:
        sys.exit(f"Unknown domain {name}: run add-domain first")


def account(address):
    for a in rows("Account"):
        if a.get("emailAddress") == address:
            return get("Account", a["id"])
    sys.exit(f"No such mailbox: {address}")


def update(acc, **fields):
    args = [f"--field={k}={v if isinstance(v, str) else json.dumps(v)}" for k, v in fields.items()]
    sw("update", "Account", acc["id"], *args)


def main(argv):
    if not argv:
        sys.exit(__doc__)
    cmd, args = argv[0], argv[1:]
    if cmd == "list":
        for a in rows("Account"):
            print(a.get("emailAddress"), a.get("description") or "")
    elif cmd == "add":
        address = args[0]
        opts = dict(zip(args[1::2], args[2::2]))
        name, domain = address.split("@")
        password = secrets.token_urlsafe(18)
        sw("create", "Account/User", "--json", json.dumps({
            "name": name, "domainId": domain_id(domain),
            "description": opts.get("--name", name),
            "credentials": {"0": {"@type": "Password", "secret": password}},
            "quotas": {"maxDiskQuota": int(float(opts.get("--quota-gb", 2)) * 1024**3)}}))
        print(f"{address} password: {password}")
    elif cmd == "password":
        acc, password = account(args[0]), secrets.token_urlsafe(18)
        creds = acc["credentials"]
        key = next(k for k, c in creds.items() if c["@type"] == "Password")
        sw("update", "Account", acc["id"], f"--field=credentials/{key}/secret={password}")
        print(f"{args[0]} password: {password}")
    elif cmd == "quota":
        acc = account(args[0])
        update(acc, quotas=dict(acc["quotas"], maxDiskQuota=int(float(args[1]) * 1024**3)))
    elif cmd == "alias":
        acc = account(args[0])
        name, domain = args[1].split("@")
        aliases = dict(acc["aliases"])
        aliases[str(max(map(int, aliases), default=-1) + 1)] = {
            "name": name, "domainId": domain_id(domain), "enable": True}
        update(acc, aliases=aliases)
    elif cmd in ("block", "unblock"):
        update(account(args[0]), permissions=BLOCK if cmd == "block" else {"@type": "Inherit"})
    elif cmd == "add-domain":
        did = domain_id(args[0], required=False)
        if not did:
            sw("create", "Domain", "--json", json.dumps({
                "name": args[0], "certificateManagement": {"@type": "Manual"},
                "dnsManagement": {"@type": "Manual"}}))
            did = domain_id(args[0])
            # keys are generated right after creation; then stop rotation (DNS is manual)
            import time; time.sleep(5)
            sw("update", "Domain", did, '--field=dkimManagement={"@type":"Manual"}')
        print(get("Domain", did)["dnsZoneFile"])
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
