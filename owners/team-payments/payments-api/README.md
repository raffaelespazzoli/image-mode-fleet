# payments-api

- `quadlet/`: FetchIt (rootless) deploys every `*.container` / supporting file on a schedule.
- `otel/`: optional OTel fragments (Fleet gitRef). Receivers/processors/pipelines only;
  pipeline exporters must be `nop/metrics` / `nop/logs`.
- `vault-agent/`: owner Vault Agent `template` stanzas (Fleet gitRef) →
  `/etc/vault-agent/conf.d/50-owner.hcl`; rendered files under `/run/secrets/app/`.

Infra (Spire/Vault/node-exporter/otelcol/FetchIt) is managed by Fleet `fedora-bootc-fleet`.
