# edge

> **Note:** The `external-edge` LXC (generic Caddy edge) is rendered and
> deployed by Ansible from the [`configuration`](../configuration) repository
> (`playbooks/caddy-v2.yml`, `templates/caddyfile-v2.j2`). This repository only
> keeps a reference Caddyfile.

## What this repository contains

- **`Caddyfile`** — reference Caddyfile with exactly two reverse proxies, driven
  by environment variables (no hostnames or upstreams in Git)

## Routing overview

- `{$CADDY_HA_DOMAIN}` → Home Assistant (`{$CADDY_HA_UPSTREAM}`)
- `{$CADDY_K8S_DOMAINS}` (explicit list, no wildcards) → Kubernetes
  ingress-nginx LoadBalancer (`{$CADDY_K8S_UPSTREAM}`); Caddy preserves the
  `Host` header. Only listed hostnames are public; the edge decides, not the
  cluster
- TLS is automatic (ACME HTTP-01/TLS-ALPN-01); ports 80/443 must be reachable

## Deployment

Set `caddy_acme_email`, `caddy_ha_domain`, `caddy_ha_upstream`,
`caddy_k8s_domains` and `caddy_k8s_upstream` in `configuration/.env`
(Git-ignored), then:

```sh
ansible-playbook playbooks/caddy-v2.yml
```

## Local validation

```sh
CADDY_ACME_EMAIL=a@b.c CADDY_HA_DOMAIN=ha.example.com CADDY_HA_UPSTREAM=http://ha:8123 \
CADDY_K8S_DOMAINS=app.example.com CADDY_K8S_UPSTREAM=http://ingress:80 \
  caddy validate --config Caddyfile
```
