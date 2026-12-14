# Owner app trees

| Path | Applied by | Purpose |
|------|------------|---------|
| `quadlet/` | FetchIt (rootless Podman, UID 1050) | Workload Quadlets |
| `otel/etc/otelcol/config.d/50-owner.yaml` | Fleet `gitRef` | Optional collector additions |

## OTel

Edit `otel/etc/otelcol/config.d/50-owner.yaml` with top-level keys
`receivers` / `processors` / `pipelines` only. Do **not** define `exporters` or
`connectors` — use infra `nop/metrics` and `nop/logs`. See
[`infra-config/otelcol.README.md`](../infra-config/otelcol.README.md).
