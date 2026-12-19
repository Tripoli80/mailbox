# Common environment for stalwart-cli on the server. Source it, do not run it.
# Scripts authenticate with an API key, so they keep working with 2FA on the admin account.
export STALWART_URL=http://127.0.0.1:8080 NO_COLOR=1
if [ -f /opt/mail/api.env ]; then
  STALWART_TOKEN=$(sed -n 's/^API_KEY=//p' /opt/mail/api.env); export STALWART_TOKEN
fi

wait_stalwart() {  # the container needs a few seconds after a restart
  for _ in $(seq 60); do curl -fsS -m 2 "$STALWART_URL/healthz/live" >/dev/null 2>&1 && return 0; sleep 1; done
  echo "Stalwart does not answer on $STALWART_URL" >&2; return 1
}
