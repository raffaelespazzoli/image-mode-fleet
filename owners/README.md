# Owner app trees

| Path | Applied by | Purpose |
|------|------------|---------|
| `quadlet/` | FetchIt (rootless Podman, UID 1050) | Workload Quadlets (one or more `.container` / `.network` / `.env` per VM). TLS consumers mount infra-provided `spiffe-svids.volume` at `/run/secrets/spiffe`. |
| `otel/etc/otelcol/config.d/50-owner.yaml` | Fleet `gitRef` | Optional collector additions |
| `vault-agent/etc/vault-agent/conf.d/50-owner.hcl` | Fleet `gitRef` | Optional Vault Agent templates |

Owners map 1:1 to OpenShift namespaces. Each app under an owner is one VM
(`vms/<owner>/<app>/`). Multiple Quadlets may share a VM (aggregation).

## Demo owners

| Owner | Apps (VMs) | Notes |
|-------|------------|-------|
| `petclinic` | `postgres`, `app` | Spring Petclinic: Postgres + REST/UI; FE+Postgres story |
| `superheroes` | `messaging`, `characters`, `battle`, `edge` | Quarkus Super Heroes full stack; FE+Kafka story |
| `team-payments` | `payments-api`, `payments-worker` | Stub example apps |
| `team-search` | `search-api`, `search-indexer` | Stub example apps |

## Data disks (infra vs owner)

Secondary disks are provisioned by **infra** via `std-vm` `dataDisks` (blank
DataVolume with virtio `serial`; infra systemd unit `imf-data-disks.service` and
udev rule `90-imf-data-disks.rules` format and mount them under `/var/mnt/<name>`
at boot and on hot-plug/unplug, owned by UID 1050).

Owners only bind-mount that path into containers, e.g.:

```ini
Volume=/var/mnt/pgdata:/var/lib/postgresql/data:Z
```

Do not create disks from Quadlets.

## Cross-VM DNS

Each VM exposes a ClusterIP Service named after `app` (see `std-vm` `service`).
On the owner **primary L2 UDN**, resolve:

`<app>.<owner>.svc.cluster.local`

Same-UDN clients only (not the default cluster network). Same-VM containers use
`127.0.0.1` or a shared Quadlet `.network`.

## OTel

Edit `otel/etc/otelcol/config.d/50-owner.yaml` with top-level keys
`receivers` / `processors` / `pipelines` only. Do **not** define `exporters` or
`connectors` — use infra `nop/metrics` and `nop/logs`. See
[`infra-config/otelcol.README.md`](../infra-config/otelcol.README.md).
