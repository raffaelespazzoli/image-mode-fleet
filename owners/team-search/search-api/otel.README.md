# Owner OTel fragments

Drop `*.yaml` under `otel/etc/otelcol/config.d/50-owner/` (guest path mirrors the
tree; no `mountPath`). Synced by Fleet `gitRef` `owner-otel`.

**Allowed top-level keys:** `receivers`, `processors`, `service` (pipelines only).

**Forbidden:** top-level `exporters` / `connectors`. Pipeline exporters must be
`nop/metrics` and/or `nop/logs` only.

See `infra-config/otelcol.README.md`.
