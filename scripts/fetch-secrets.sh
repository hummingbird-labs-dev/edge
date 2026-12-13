#!/usr/bin/env bash
# Fetches the edge deploy secrets straight from Infisical using the runner pod's
# Kubernetes service account (Kubernetes auth). Writes one file per secret into
# the directory given as $1. Connection details come from the environment:
#   INFISICAL_URL, INFISICAL_IDENTITY_ID, INFISICAL_PROJECT_SLUG,
#   INFISICAL_ENVIRONMENT (default prod), INFISICAL_SECRET_PATH (default /edge)
set -euo pipefail

out="${1:?usage: fetch-secrets.sh <output-dir>}"
: "${INFISICAL_URL:?}" "${INFISICAL_IDENTITY_ID:?}" "${INFISICAL_PROJECT_SLUG:?}"
env_slug="${INFISICAL_ENVIRONMENT:-prod}"
path="${INFISICAL_SECRET_PATH:-/edge}"

jwt="$(cat /var/run/secrets/kubernetes.io/serviceaccount/token)"
token="$(jq -n --arg id "$INFISICAL_IDENTITY_ID" --arg jwt "$jwt" '{identityId: $id, jwt: $jwt}' |
  curl -fsS -X POST -H 'Content-Type: application/json' -d @- \
    "${INFISICAL_URL}/api/v1/auth/kubernetes-auth/login" | jq -er .accessToken)"
echo "::add-mask::${token}"

umask 077
mkdir -p "$out"
curl -fsS -G -H "Authorization: Bearer ${token}" \
  --data-urlencode "workspaceSlug=${INFISICAL_PROJECT_SLUG}" \
  --data-urlencode "environment=${env_slug}" \
  --data-urlencode "secretPath=${path}" \
  "${INFISICAL_URL}/api/v3/secrets/raw" |
  jq -r '.secrets[] | [.secretKey, (.secretValue | @base64)] | @tsv' |
  while IFS=$'\t' read -r key value; do
    printf '%s' "$value" | base64 -d > "${out}/${key}"
    # Mask each single-line value so it never shows up in workflow logs.
    v="$(cat "${out}/${key}")"
    if [[ -n "$v" && "$v" != *$'\n'* ]]; then echo "::add-mask::${v}"; fi
  done
echo "fetched keys from ${path}:" && ls "$out"
