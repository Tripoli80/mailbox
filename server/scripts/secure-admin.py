#!/usr/bin/env python3
"""One-time: create the automation API key, then give the admin a fresh password.
2FA is optional: the admin turns it on at https://mail.<domain>/account ("Set up TOTP").
Secrets are written to /opt/mail/{api,admin}.env (0600) and never printed."""
import json, os, re, secrets, subprocess

os.umask(0o077)


def read(path):
    with open(path) as f:
        return dict(l.strip().split("=", 1) for l in f if "=" in l)


admin = read("/opt/mail/admin.env")
env = dict(os.environ, STALWART_URL="http://127.0.0.1:8080", NO_COLOR="1",
           STALWART_USER=admin["ADMIN_USER"], STALWART_PASSWORD=admin["ADMIN_PASSWORD"])
env.pop("STALWART_TOKEN", None)


def sw(*args):
    p = subprocess.run(["stalwart-cli", *args], env=env, capture_output=True, text=True)
    if p.returncode:
        raise SystemExit(f"{args[:2]}: {p.stderr.strip()}")
    return p.stdout


out = sw("create", "ApiKey", "--json", json.dumps({
    "description": "server scripts (mail-user.sh)", "permissions": {"@type": "Inherit"},
    "allowedIps": {"172.30.25.0/24": True}}))
key = re.search(r'Secret:\s*(\S+)', out)
if not key:
    raise SystemExit("API key secret not found in output")
with open("/opt/mail/api.env", "w") as f:
    f.write(f"API_KEY={key.group(1)}\n")

password = secrets.token_urlsafe(24)
sw("update", "AccountPassword", "--json", json.dumps({
    "currentSecret": admin["ADMIN_PASSWORD"], "secret": password}))
with open("/opt/mail/admin.env", "w") as f:
    f.write(f"ADMIN_USER={admin['ADMIN_USER']}\nADMIN_PASSWORD={password}\n")
print("admin: new password set, API key stored")
