# edge

Caddy configuration for the two edge hosts:

| Folder      | Host            | How it is applied                                      |
| ----------- | --------------- | ------------------------------------------------------ |
| `external/` | `external-edge` | Deployed by GitHub Actions when `main` changes         |
| `internal/` | `internal-edge` | Deployed by GitHub Actions when `main` changes         |

Edit a Caddyfile, merge to `main`, and the pipeline validates it, installs it on the matching host and
reloads Caddy. The environment (`/etc/caddy/caddy.env`) is not part of the pipeline: an Infisical agent on
each host renders it from Infisical and restarts Caddy when a value changes (see
[`configuration`](../configuration)). `internal/Caddyfile` is a single site
block per destination, all with Cloudflare DNS-01 TLS: `infisical.<LAN_DOMAIN>` and
`registry.<LAN_DOMAIN>` go to their own LXCs (outside the cluster), and everything else in
`INTERNAL_HOSTS` goes to `CLUSTER_UPSTREAM` (the cluster ingress).

## How it works

```text
edit a Caddyfile -> PR (validate) -> merge to main -> each edge host pulls it (about every 2 minutes) -> validate -> reload
```

- Nothing is pushed to the hosts and the repo holds no deploy secrets. The workflow
  (`.github/workflows/validate.yml`) only runs `caddy validate` on the external Caddyfile for pull
  requests and pushes.
- Each host runs the `caddyfile-sync` systemd timer (installed by
  [`configuration`](../configuration)). It downloads its Caddyfile from `main` of this public repo
  (`external/Caddyfile` or `internal/Caddyfile`; the raw.githubusercontent.com CDN can add up to
  about 5 minutes), validates it with `caddy validate` against the host's own `caddy.env`, and
  reloads Caddy only if the file changed and is valid. An invalid file is rejected and logged
  (`journalctl -u caddyfile-sync`), and the running Caddyfile stays. A failed reload restores the
  previous file. The internal Caddyfile needs the Cloudflare DNS module, so only the host can
  validate it.
- The environment (`/etc/caddy/caddy.env`) is rendered from Infisical by the host's Infisical agent.
- Anyone who can merge to `main` can change what the edge serves, so protect `main` (required review).

## Adding or removing a hostname

Edit `external/Caddyfile` and add a site block with an **explicit** hostname (no
wildcards), then open a PR and merge it:

```caddyfile
{$CADDY_APP_HOST} {
  reverse_proxy {$CADDY_K8S_UPSTREAM}
}
```

Also create the DNS record pointing at the edge host. Remove the block to
unpublish. Hostnames, upstream addresses, the ACME email and the Cloudflare token are not in git:
they are environment placeholders (`{$CADDY_HA_UPSTREAM}`, `{$INTERNAL_HOSTS}`, ...)
loaded from `/etc/caddy/caddy.env`, which the host's Infisical agent renders from Infisical
(within about a minute of a change). A new placeholder needs a matching Infisical key.

## Caddy environment (Infisical)

In project `hummingbirdlabs-dev-m77-b`, env `prod`, each host's Infisical agent renders every key in
its folder into that host's `caddy.env`. Keys Caddy needs (a missing one makes `caddy validate` fail on the
next deploy):

| Folder           | Required keys                                                                                   |
| ---------------- | ----------------------------------------------------------------------------------------------- |
| `/edge/external` | `CADDY_ACME_EMAIL`, `CADDY_ROOT_HOST`, `CADDY_HA_HOST`, `CADDY_HA_UPSTREAM`, `CADDY_K8S_UPSTREAM` |
| `/edge/internal` | `CLOUDFLARE_API_TOKEN`, `CADDY_ACME_EMAIL`, `LAN_DOMAIN`, `INFISICAL_UPSTREAM`, `REGISTRY_UPSTREAM`, `INTERNAL_HOSTS`, `CLUSTER_UPSTREAM` |

Values must be single-line and shell-safe (no spaces). Each host's machine identity needs read
access to its own folder only. To change a value, edit it in Infisical; the agent picks it up and restarts Caddy. No deploy run is needed.

`LAN_DOMAIN` is the same domain as `lan_domain` in `configuration/.env` and `DOMAIN` in the
platform repo's `cluster-vars`. `INFISICAL_UPSTREAM` and `REGISTRY_UPSTREAM` are the LXC
addresses, e.g. `http://<ip>:8080` and `http://<ip>:5000`.

`INTERNAL_HOSTS` must include every hostname served from the cluster, including the Grafana
hostname (`GRAFANA_HOSTNAME` in `/platform-services/monitoring`, see the [`platform`](../platform) README), and
LAN DNS must resolve it to the internal edge.

## One-time setup

1. Provision the LXC with Terraform and bootstrap it from
   [`configuration`](../configuration): `ansible-playbook playbooks/external-edge.yml`
   (internal: `playbooks/internal-edge.yml`). It installs Caddy, creates the unprivileged
   `caddy-config` account, installs the `caddyfile-sync` timer and the Infisical agent, and
   seeds an empty `caddy.env` and Caddyfile.
2. In Infisical (project `hummingbirdlabs-dev-m77-b`, env `prod`) create one Universal Auth machine
   identity per host with read access to `/edge/external` or `/edge/internal`, and put its
   credentials in `configuration/.env` (see its `.env.example`).
3. Add the `/edge/external` and `/edge/internal` keys listed above.

## Local validation

```sh
CADDY_ACME_EMAIL=a@b.c CADDY_ROOT_HOST=example.com CADDY_HA_HOST=ha.example.com CADDY_HA_UPSTREAM=http://ha:8123 CADDY_K8S_UPSTREAM=http://k8s:80 \
  caddy validate --config external/Caddyfile --adapter caddyfile
```
