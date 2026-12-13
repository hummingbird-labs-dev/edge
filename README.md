# edge

Caddy configuration for the two edge hosts:

| Folder      | Host            | How it is applied                                      |
| ----------- | --------------- | ------------------------------------------------------ |
| `external/` | `external-edge` | Deployed by GitHub Actions when `main` changes         |
| `internal/` | `internal-edge` | Reference only; rendered by Ansible in `configuration` |

Edit `external/Caddyfile`, merge to `main`, and the pipeline validates it,
installs it on the host, and reloads Caddy. `internal/Caddyfile` documents the
LAN wildcard-TLS config as a single site block (`INTERNAL_HOSTS` routed to
`INTERNAL_UPSTREAM`). The live file is still rendered by
`configuration/templates/internal-edge.Caddyfile.j2`, which has per-service
upstreams, so it is not a literal copy.

## How it works

```text
edit external/Caddyfile -> PR (validate) -> merge to main -> arc-runner-set -> ssh -> validate, install, reload
```

- Pull requests run `caddy validate` only.
- Pushes to `main` that change `external/`, `scripts/**` or the workflow also run
  `scripts/deploy.sh` on the self-hosted `arc-runner-set` runner. It copies the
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
   [`configuration`](../configuration): `ansible-playbook playbooks/caddy-v2.yml`.
   It installs Caddy, writes `caddy.env`, and creates the `edge-deploy` user
   with the deploy public key.
2. Add these repository secrets here: `EDGE_HOST` (the edge host address),
   `EDGE_DEPLOY_SSH_KEY` (private key matching `caddy_deploy_public_key` in
   `configuration/.env`) and `EDGE_KNOWN_HOSTS` (the host's pinned
   `ssh-keyscan -t ed25519` line).

To change an upstream or the ACME email, edit `configuration/.env` and re-run
the playbook with `--tags config`.

## Local validation

```sh
CADDY_ACME_EMAIL=a@b.c CADDY_ROOT_HOST=example.com CADDY_HA_HOST=ha.example.com CADDY_HA_UPSTREAM=http://ha:8123 CADDY_K8S_UPSTREAM=http://k8s:80 \
  caddy validate --config external/Caddyfile --adapter caddyfile
```
