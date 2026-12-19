#!/usr/bin/env python3
"""Add a DNS record to the Cloudflare zone, never overwriting an existing one.

usage: CLOUDFLARE token in $TOKEN;  cf-dns.py ZONE TYPE NAME CONTENT [PRIORITY]
"""
import json, os, sys, urllib.request, urllib.error

API = "https://api.cloudflare.com/client/v4"


def call(path, body=None):
    req = urllib.request.Request(API + path, data=json.dumps(body).encode() if body else None,
                                 headers={"Authorization": "Bearer " + os.environ["TOKEN"],
                                          "Content-Type": "application/json"})
    try:
        return json.load(urllib.request.urlopen(req))
    except urllib.error.HTTPError as e:
        sys.exit(f"Cloudflare: {e.code} {e.read().decode()}")


def main():
    zone, rtype, name, content, *prio = sys.argv[1:]
    zid = call(f"/zones?name={zone}")["result"][0]["id"]
    existing = call(f"/zones/{zid}/dns_records?name={name}&per_page=100")["result"]
    same = [r for r in existing if r["type"] == rtype]
    if rtype == "TXT":  # several TXT per name are fine; SPF/DMARC/DKIM must stay single
        tag = content.split(";")[0].split(" ")[0]
        same = [r for r in same if r["content"].strip('"').startswith(tag)]
    if same or any(r["type"] == "CNAME" for r in existing) or (rtype == "CNAME" and existing):
        print(f"SKIP {rtype} {name}: already present: {[r['content'][:60] for r in existing]}")
        return
    body = {"type": rtype, "name": name, "content": content, "ttl": 300}
    if rtype in ("A", "AAAA", "CNAME"):
        body["proxied"] = False  # mail protocols cannot go through the Cloudflare proxy
    if rtype == "MX":
        body["priority"] = int(prio[0])
    if rtype == "SRV":
        p, w, port, target = content.split()
        del body["content"]
        body["data"] = {"priority": int(p), "weight": int(w), "port": int(port), "target": target.rstrip(".")}
    call(f"/zones/{zid}/dns_records", body)
    print(f"ADD  {rtype} {name} {content[:70]}")


if __name__ == "__main__":
    main()
