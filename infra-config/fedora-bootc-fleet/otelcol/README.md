# Infra OpenTelemetry Collector config

Path: `infra-config/fedora-bootc-fleet/otelcol/`. Synced by Fleet `gitRef`
`org-otelcol` to `/etc/otelcol/config.d/00-infra/`. Owner fragments land in
`50-owner/` from `owners/<owner>/<app>/otel/`.

## Merge order

`/usr/libexec/org/otelcol-start.sh` validates owner YAML, then runs:

```text
otelcol-contrib \
  --config=file:/etc/otelcol/config.d/00-infra/<sorted>.yaml \
  --config=file:/etc/otelcol/config.d/50-owner/<sorted>.yaml
```

OTel deep-merges configs in that order.

## Infra files

| File | Role |
|------|------|
| `00-exporters.yaml` | **Only** place that defines exporters (`nop/metrics`, `nop/logs`) |
| `10-node-exporter.yaml` | Scrape `127.0.0.1:9100` |
| `20-spire.yaml` | Scrape SPIRE Prometheus `127.0.0.1:9988` (`metrics_path: /`) |
| `30-journal.yaml` | `journald` via host `journalctl` (`root_path: /host`) |
| `40-audit.yaml` | `filelog` on `/var/log/audit/audit.log` |
| `90-pipelines.yaml` | Infra pipelines → nop sinks |

## Sink lockdown

Owners must not define top-level `exporters` or `connectors`. If an owner pipeline
lists exporters, only `nop/metrics` and `nop/logs` are allowed. Enforcement is in
`otelcol-start.sh` at container start (Git CODEOWNERS still protects which trees
humans can edit).

## Example owner fragment

```yaml
receivers:
  prometheus/payments-api:
    config:
      scrape_configs:
        - job_name: payments-api
          scrape_interval: 30s
          static_configs:
            - targets: ["127.0.0.1:8080"]

service:
  pipelines:
    metrics/payments-api:
      receivers: [prometheus/payments-api]
      exporters: [nop/metrics]
```
