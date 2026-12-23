# Vault Agent config (infra + owner)

Vault Agent composes **all** files under `/etc/vault-agent/conf.d`
([`-config` directory](https://developer.hashicorp.com/vault/docs/agent-and-proxy/agent#start-vault-agent)).

| Source | Guest path | Who |
|--------|------------|-----|
| Fleet inline `vault-agent-auth` | `/etc/vault-agent/conf.d/00-auth.hcl` | Infra (JWT role = device `alias`) |
| `infra-config/.../etc/vault-agent/ca.crt` | `/etc/vault-agent/ca.crt` | Infra |
| Fleet gitRef `owner-vault-agent` | `/etc/vault-agent/conf.d/50-owner.hcl` (+ optional `.ctmpl`) | Owner |

Owner tree in git (only under `etc/` — no README or other files at the
`vault-agent/` root; FlightCTL would try to write them on guest `/`):

```text
owners/<owner>/<app>/vault-agent/etc/vault-agent/conf.d/50-owner.hcl
```

## Owner file rules

- **Only** `template` / `template_config` stanzas (no `vault` / `auto_auth`).
- Prefer destinations under `/run/secrets/app/` (host path behind the `vault-secrets` bind volume).
- Paths must be allowed by the JWT role’s Vault policies (demo: `secret/data/experiment/*`).
- **Empty or fully commented `50-owner.hcl` is OK** — Agent authenticates and
  writes `/run/vault/token` with zero templates. Do not leave live `template`
  blocks pointing at missing secrets (Agent will retry and log errors forever).

## Example

```hcl
template {
  contents = "{{ with secret \"secret/data/experiment/demo\" }}{{ .Data.data.message }}{{ end }}"
  destination = "/run/secrets/app/demo.message"
  perms = "0640"
}
```

After changing owner templates, restart `vault-agent-*-vault-agent.service` on the guest
(or wait for the next Fleet/app apply that restarts the unit).
