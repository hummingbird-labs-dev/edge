#!/usr/bin/env bash
# Usage: deploy.sh <external|internal>
# Deploys ./<target>/Caddyfile and the Caddy environment (one file per key in
# $EDGE_ENV_DIR, fetched from Infisical) to that edge host: validate with the new
# environment, install both, restart Caddy if the environment changed (reload
# otherwise), and roll back to the previous files if that fails.
set -euo pipefail

folder="${1:?usage: deploy.sh <external|internal>}"
test -f "${folder}/Caddyfile"
: "${EDGE_HOST:?EDGE_HOST is required}"
: "${EDGE_SSH_KEY_FILE:?EDGE_SSH_KEY_FILE is required}"
: "${EDGE_KNOWN_HOSTS_FILE:?EDGE_KNOWN_HOSTS_FILE is required}"
: "${EDGE_ENV_DIR:?EDGE_ENV_DIR is required}"

case "$folder" in
  external) required=(CADDY_ACME_EMAIL CADDY_ROOT_HOST CADDY_HA_HOST CADDY_HA_UPSTREAM CADDY_K8S_UPSTREAM) ;;
  internal) required=(CLOUDFLARE_API_TOKEN CADDY_ACME_EMAIL INTERNAL_HOSTS INTERNAL_UPSTREAM) ;;
  *) echo "unknown target: $folder" >&2; exit 2 ;;
esac

umask 077
env_file="$(mktemp)"
trap 'rm -f "$env_file"' EXIT
for key in "${required[@]}"; do
  if [[ ! -s "${EDGE_ENV_DIR}/${key}" ]]; then
    echo "missing Infisical secret ${key} for ${folder}-edge" >&2
    exit 1
  fi
done
# Every key found for this target becomes a line of caddy.env.
for f in "$EDGE_ENV_DIR"/*; do
  printf '%s=%s\n' "$(basename "$f")" "$(cat "$f")" >> "$env_file"
done

ssh_opts=(-i "$EDGE_SSH_KEY_FILE" -o UserKnownHostsFile="$EDGE_KNOWN_HOSTS_FILE"
  -o StrictHostKeyChecking=yes -o IdentitiesOnly=yes -o BatchMode=yes)
target="edge-deploy@${EDGE_HOST}"

scp "${ssh_opts[@]}" "${folder}/Caddyfile" "${target}:/tmp/Caddyfile.new"
scp "${ssh_opts[@]}" "$env_file" "${target}:/tmp/caddy.env.new"

ssh "${ssh_opts[@]}" "$target" bash -s <<'REMOTE'
set -euo pipefail
umask 077
cfg=/etc/caddy/Caddyfile
env=/etc/caddy/caddy.env
trap 'rm -f /tmp/Caddyfile.new /tmp/caddy.env.new' EXIT

set -a; . /tmp/caddy.env.new; set +a
caddy validate --config /tmp/Caddyfile.new --adapter caddyfile

cp "$cfg" /tmp/Caddyfile.prev
touch "$env"
cp "$env" /tmp/caddy.env.prev
env_changed=true
if cmp -s /tmp/caddy.env.new "$env"; then env_changed=false; fi

cat /tmp/Caddyfile.new > "$cfg"
cat /tmp/caddy.env.new > "$env"
if [ "$env_changed" = true ]; then action=restart; else action=reload; fi

if ! sudo -n /usr/bin/systemctl "$action" caddy; then
  echo "${action} failed, restoring previous Caddyfile and environment" >&2
  cat /tmp/Caddyfile.prev > "$cfg"
  cat /tmp/caddy.env.prev > "$env"
  sudo -n /usr/bin/systemctl "$action" caddy
  rm -f /tmp/Caddyfile.prev /tmp/caddy.env.prev
  exit 1
fi
rm -f /tmp/Caddyfile.prev /tmp/caddy.env.prev
echo "Caddyfile and environment deployed, Caddy ${action}ed"
REMOTE
