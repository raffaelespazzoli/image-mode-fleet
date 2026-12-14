# Owner OTel

Edit `otel/etc/otelcol/config.d/50-owner.yaml` (guest
`/etc/otelcol/config.d/50-owner.yaml`). Add receivers / processors / pipelines only;
use infra exporters `nop/metrics` or `nop/logs`. See `infra-config/otelcol.README.md`.
