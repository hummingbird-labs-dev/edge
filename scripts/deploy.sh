#!/usr/bin/env bash
# Usage: deploy.sh <external|internal>
# Deploys ./<target>/Caddyfile to that edge host: validate, install, reload,
# and roll back to the previous Caddyfile if the reload fails.
set -euo pipefail

folder="${1:?usage: deploy.sh <external|internal>}"
test -f "${folder}/Caddyfile"
: "${EDGE_HOST:?EDGE_HOST is required}"
: "${EDGE_SSH_KEY_FILE:?EDGE_SSH_KEY_FILE is required}"
: "${EDGE_KNOWN_HOSTS_FILE:?EDGE_KNOWN_HOSTS_FILE is required}"

ssh_opts=(-i "$EDGE_SSH_KEY_FILE" -o UserKnownHostsFile="$EDGE_KNOWN_HOSTS_FILE"
  -o StrictHostKeyChecking=yes -o IdentitiesOnly=yes -o BatchMode=yes)
target="edge-deploy@${EDGE_HOST}"

scp "${ssh_opts[@]}" "${folder}/Caddyfile" "${target}:/tmp/Caddyfile.new"

ssh "${ssh_opts[@]}" "$target" bash -s <<'REMOTE'
set -euo pipefail
cfg=/etc/caddy/Caddyfile
set -a; . /etc/caddy/caddy.env; set +a
caddy validate --config /tmp/Caddyfile.new --adapter caddyfile
cp "$cfg" /tmp/Caddyfile.prev
cat /tmp/Caddyfile.new > "$cfg"
if ! sudo -n /usr/bin/systemctl reload caddy; then
  echo "reload failed, restoring previous Caddyfile" >&2
  cat /tmp/Caddyfile.prev > "$cfg"
  sudo -n /usr/bin/systemctl reload caddy
  exit 1
fi
rm -f /tmp/Caddyfile.new
echo "Caddyfile deployed and Caddy reloaded"
REMOTE
