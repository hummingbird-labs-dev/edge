# edge

> **Note:** The standalone `home-assistant-edge` LXC proxy is now rendered and
> deployed directly by Ansible in the
> [`configuration`](../configuration) repository (`playbooks/caddy.yml` and
> `templates/Caddyfile.j2`), without the pull-based polling agent. This
> repository is kept aligned with that single-site configuration.

## What this repository contains

- **`Caddyfile`** — reference Caddyfile for the standalone Home Assistant edge
  reverse proxy (`ha.hummingbirdlabs.dev`) using Cloudflare DNS-01 TLS

## Routing overview

- `ha.hummingbirdlabs.dev` → reverse proxy to `{$HOMEASSISTANT_UPSTREAM}` with
  Cloudflare DNS-01 TLS (`{env.CLOUDFLARE_API_TOKEN}`)

## Deployment

Edge configuration is applied directly via Ansible from
[`configuration`](../configuration):

```sh
ansible-playbook playbooks/caddy.yml
```

## Local validation

Validate the reference `Caddyfile` locally with Caddy:

```sh
caddy validate --config Caddyfile --envfile .env
```
