# Owner OTel fragments

Drop `*.yaml` here for extra receivers / processors / pipelines. Synced by Fleet
`gitRef` to `/etc/otelcol/config.d/50-owner` (not FetchIt).

**Allowed top-level keys:** `receivers`, `processors`, `service` (pipelines only).

**Forbidden:** top-level `exporters` / `connectors`. Pipeline `exporters` must be
`nop/metrics` and/or `nop/logs` only (infra owns sinks).

See [`infra-config/fedora-bootc-fleet/otelcol/README.md`](../../../../infra-config/fedora-bootc-fleet/otelcol/README.md).
