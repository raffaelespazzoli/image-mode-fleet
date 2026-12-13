# Owner configuration (FetchIt + OTel)

Each `owners/<owner>/<app>/` tree has:

| Path | Delivered by | Purpose |
|------|--------------|---------|
| `quadlet/` | FetchIt (rootless) | Owner workload units |
| `otel/etc/otelcol/config.d/50-owner/` | Fleet `gitRef` (tree maps to guest `/etc/…`) | Optional collector fragments |

## Quadlet (FetchIt)

- FlightCTL Fleet installs FetchIt with a **fixed** `quadlet` method (no ConfigReload).
- FetchIt polls this repo path and deploys all units at the bundle root to the rootless
  `owner` user on the VM.
- Add or remove apps by adding or deleting `*.container` (and `.env` / volumes) in
  `quadlet/`. Do not put platform agents here.

## OTel (Fleet gitRef)

Owners may add `*.yaml` under `otel/etc/otelcol/config.d/50-owner/` with top-level keys
**`receivers`**, **`processors`**, and optionally **`service`** (pipelines). They must
**not** define `exporters` or `connectors`. Pipeline exporters may only reference infra
nop sinks: `nop/metrics`, `nop/logs`. The host start script rejects violations before the
collector starts.

Demo repo URL is shared with infra; in production this would typically be the team's own Git repo (Fleet would only change `url` / `targetPath` templating).
