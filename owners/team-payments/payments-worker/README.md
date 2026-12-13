# payments-worker

- `quadlet/`: FetchIt (rootless) deploys every `*.container` / supporting file on a schedule.
- `otel/`: optional OTel fragments (Fleet gitRef). Receivers/processors/pipelines only;
  pipeline exporters must be `nop/metrics` / `nop/logs`.

Infra (Spire/Vault/node-exporter/otelcol/FetchIt) is managed by Fleet `fedora-bootc-fleet`.
