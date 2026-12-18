# Infra OpenTelemetry Collector config

Synced as a single platform file:

`infra-config/fedora-bootc-fleet/etc/otelcol/config.d/00-infra.yaml`
→ guest `/etc/otelcol/config.d/00-infra.yaml`

Owner file (Fleet `owner-otel` gitRef):

`owners/<owner>/<app>/otel/etc/otelcol/config.d/50-owner.yaml`
→ guest `/etc/otelcol/config.d/50-owner.yaml`

## Merge

The otelcol Quadlet passes both files ([Collector multi-config](https://opentelemetry.io/docs/collector/configuration/)):

```text
otelcol-contrib \
  --config=file:/etc/otelcol/config.d/00-infra.yaml \
  --config=file:/etc/otelcol/config.d/50-owner.yaml
```

OTel deep-merges them in that order. No start wrapper script.

## Infra file

Defines **exporters** (`nop/metrics`, `nop/logs`, `nop/traces`), infra receivers (node_exporter, SPIRE, journal, audit), and infra pipelines.

## Sink lockdown

Owners must not define top-level `exporters` or `connectors`. Prefer
`exporters: [nop/metrics]` / `[nop/logs]` / `[nop/traces]` in owner pipelines. Enforced via Git
CODEOWNERS / review (not at container start).

## Example owner file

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
