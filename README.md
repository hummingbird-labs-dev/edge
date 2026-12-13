# edge

Caddy configuration for the two edge hosts:

| Folder      | Host            | How it is applied                                      |
| ----------- | --------------- | ------------------------------------------------------ |
| `external/` | `external-edge` | Deployed by GitHub Actions when `main` changes         |
| `internal/` | `internal-edge` | Deployed by GitHub Actions when `main` changes         |

Edit the Caddyfile, merge to `main`, and the pipeline validates it, installs it
on the matching host, and reloads Caddy. `internal/Caddyfile` is a single site
block (`INTERNAL_HOSTS` routed to `INTERNAL_UPSTREAM`) with Cloudflare DNS-01 TLS.

## How it works

```text
edit external/Caddyfile -> PR (validate) -> merge to main -> arc-runner-set -> ssh -> validate, install, reload
```

- Pull requests run `caddy validate` only.
- Pushes to `main` that change `external/`, `internal/`, `scripts/**` or the workflow also run
  `scripts/deploy.sh <external|internal>` (one matrix job per host) on the self-hosted `arc-runner-set` runner. It copies the
  file to the host as the restricted `edge-deploy` user, validates it there,
  replaces `/etc/caddy/Caddyfile`, and reloads Caddy. If the reload fails the
  previous Caddyfile is restored.
- `edge-deploy` can only replace the Caddyfile and run
  `sudo systemctl reload caddy`.

## Adding or removing a hostname

Edit `external/Caddyfile` and add a site block with an **explicit** hostname (no
wildcards), then open a PR and merge it:

```caddyfile
{$CADDY_APP_HOST} {
  reverse_proxy {$CADDY_K8S_UPSTREAM}
}
```

Also create the DNS record pointing at the edge host. Remove the block to
unpublish. Upstream addresses and the ACME email are not in git: they come from
environment placeholders (`{$CADDY_HA_UPSTREAM}`, `{$CADDY_K8S_UPSTREAM}`,
`{$CADDY_ACME_EMAIL}`) loaded from `/etc/caddy/caddy.env` on the host.

## One-time setup

1. Provision the LXC with Terraform and bootstrap it from
   [`configuration`](../configuration): `ansible-playbook playbooks/caddy-v2.yml` (internal: `playbooks/internal-edge.yml`).
   It installs Caddy, writes `caddy.env`, and creates the `edge-deploy` user
   with the deploy public key.
2. In Infisical (project `hummingbirdlabs-dev-m77-b`, env `prod`, path `/edge`) add
   `EXTERNAL_EDGE_HOST` and `INTERNAL_EDGE_HOST` (the host addresses),
   `EDGE_DEPLOY_SSH_KEY` (private key matching `caddy_deploy_public_key` in
   `configuration/.env`) and `EDGE_KNOWN_HOSTS` (the pinned
   `ssh-keyscan -t ed25519` lines for both hosts). The workflow fetches them
   at run time with `scripts/fetch-secrets.sh`, logging in to Infisical as the
   runner pod's Kubernetes service account (a machine identity using Kubernetes
   auth, allowed for `arc-runners/default`, with read access to `/edge`). Its ID and the
   other `INFISICAL_*` settings are set on the runner in the `platform` repo. No deploy
   secrets live in GitHub or in a Kubernetes Secret.

To change an upstream or the ACME email, edit `configuration/.env` and re-run
the playbook with `--tags config`.

## Local validation

```sh
CADDY_ACME_EMAIL=a@b.c CADDY_ROOT_HOST=example.com CADDY_HA_HOST=ha.example.com CADDY_HA_UPSTREAM=http://ha:8123 CADDY_K8S_UPSTREAM=http://k8s:80 \
  caddy validate --config external/Caddyfile --adapter caddyfile
```
