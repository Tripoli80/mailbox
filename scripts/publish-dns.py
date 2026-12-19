#!/usr/bin/env python3
"""Publish the records Stalwart recommends for a domain into Cloudflare (adds only, never overwrites).

usage: mail-user.sh add-domain DOMAIN > zone.txt   (on the server)
       TOKEN=... publish-dns.py DOMAIN zone.txt
DMARC is published as p=quarantine.
"""
import os, re, subprocess, sys

domain, zonefile = sys.argv[1:3]
text = open(zonefile).read()
# join the parenthesised multi-string TXT records into one value
text = re.sub(r"\(\s*(.*?)\s*\)\n", lambda m: '"' + "".join(re.findall(r'"([^"]*)"', m.group(1))) + '"\n',
              text, flags=re.S)
tool = os.path.join(os.path.dirname(os.path.abspath(__file__)), "cf-dns.py")
for line in text.splitlines():
    m = re.match(r"(\S+?)\.?\s+IN\s+(\S+)\s+(.+)", line)
    if not m:
        continue
    name, rtype, value = m.groups()
    args = []
    if rtype == "TXT":
        value = value.strip('"')
        if name.startswith("_dmarc."):
            value = value.replace("p=reject", "p=quarantine")
        args = [value]
    elif rtype == "MX":
        prio, target = value.split()
        args = [target.rstrip("."), prio]
    elif rtype == "CNAME":
        args = [value.rstrip(".")]
    elif rtype == "SRV":
        args = [value]
    else:
        continue
    subprocess.run([sys.executable, tool, domain, rtype, name, *args], check=True)
