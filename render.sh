#!/usr/bin/env bash
# Put your own domain in place of the example.com placeholder.   usage: ./render.sh mydomain.com [outdir]
set -euo pipefail
domain=${1:?usage: ./render.sh mydomain.com [outdir]}
[[ $domain =~ ^[a-z0-9-]+(\.[a-z0-9-]+)+$ ]] || { echo "not a domain name: $domain" >&2; exit 1; }
cd "$(dirname "$0")"
out=${2:-build}
[ ! -e "$out" ] || { echo "$out already exists: remove it or name another directory" >&2; exit 1; }
mkdir -p "$out"
cp -a server scripts "$out"/
# the nginx site file carries the domain in its name
mv "$out/server/nginx/mail.example.com.conf" "$out/server/nginx/mail.$domain.conf"
grep -rl 'example\.com' "$out" | xargs sed -i "s/example\.com/$domain/g"
echo "ready: $out/"
