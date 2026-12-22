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
edit a Caddyfile -> PR (validate) -> merge to main -> arc-runner-set -> ssh -> validate, install, reload
```

- Pull requests run `caddy validate` only.
- Pushes to `main` that change `external/`, `internal/` or the workflow also run the
  `deploy` job (one matrix job per host, all steps inline in
  `.github/workflows/deploy.yml`) on the self-hosted `arc-runner-set` runner. It copies
  the Caddyfile to the host as the restricted `edge-deploy` user, validates it there against the
  host's own `caddy.env`, replaces `/etc/caddy/Caddyfile` and reloads Caddy. If that fails the
  previous file is restored. The runner still reads the deploy secrets (SSH key, known hosts,
  host addresses) from Infisical `/edge`.
- `edge-deploy` can only replace the Caddyfile and run `sudo systemctl reload caddy` /
  `restart caddy` (the restart is used by the host's Infisical agent).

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

Values must be single-line and shell-safe (no spaces). The runner's Infisical identity
needs read access to `/edge/**`. To change a value, edit it in Infisical; the agent picks it up and restarts Caddy. No deploy run is needed.

`LAN_DOMAIN` is the same domain as `lan_domain` in `configuration/.env` and `DOMAIN` in the
platform repo's `cluster-vars`. `INFISICAL_UPSTREAM` and `REGISTRY_UPSTREAM` are the LXC
addresses, e.g. `http://<ip>:8080` and `http://<ip>:5000`. **Merging this adds the explicit
`infisical` and `registry` site blocks, which immediately send those hostnames to the LXCs:
do it only at the cutover step of
[`infrastructure/docs/lxc-services.md`](../infrastructure/docs/lxc-services.md).**

`INTERNAL_HOSTS` must include every hostname served from the cluster, including the Grafana
hostname (`GRAFANA_HOSTNAME` in `/platform-services/monitoring`, see the [`platform`](../platform) README), and
LAN DNS must resolve it to the internal edge.

## One-time setup

1. Provision the LXC with Terraform and bootstrap it from
   [`configuration`](../configuration): `ansible-playbook playbooks/external-edge.yml`
   (internal: `playbooks/internal-edge.yml`). It installs Caddy, seeds an empty
   `caddy.env` and Caddyfile, and creates the `edge-deploy` user with the deploy public key.
2. In Infisical (project `hummingbirdlabs-dev-m77-b`, env `prod`, path `/edge`) add
   `EXTERNAL_EDGE_HOST` and `INTERNAL_EDGE_HOST` (the host addresses),
   `EDGE_DEPLOY_SSH_KEY` (private key matching `caddy_deploy_public_key` in
   `configuration/.env`) and `EDGE_KNOWN_HOSTS` (the pinned
   `ssh-keyscan -t ed25519` lines for both hosts). The "Fetch secrets from Infisical"
   step reads them at run time, logging in as the runner pod's Kubernetes service
   account (a machine identity using Kubernetes auth, allowed for `arc-runners/default`,
   with read access to `/edge`). Its ID and the other `INFISICAL_*` settings are set on
   the runner in the `platform` repo. No deploy secrets live in GitHub or in a
   Kubernetes Secret.
3. Add the `/edge/external` and `/edge/internal` keys listed above.

## Local validation

```sh
CADDY_ACME_EMAIL=a@b.c CADDY_ROOT_HOST=example.com CADDY_HA_HOST=ha.example.com CADDY_HA_UPSTREAM=http://ha:8123 CADDY_K8S_UPSTREAM=http://k8s:80 \
  caddy validate --config external/Caddyfile --adapter caddyfile
```
