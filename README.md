# image-mode-fleet

GitOps configuration for bootc (image mode) VMs on OpenShift Virtualization, managed by
Argo CD (Kubernetes side), Flight Control (infra on the guest), and FetchIt (owner apps).

## Design: Fleet infra + FetchIt owners

VMs join Flight Control fleet `fedora-bootc-fleet` ([`fleets/fedora-bootc-fleet.yaml`](fleets/fedora-bootc-fleet.yaml)).

**Infra (Fleet):**

1. Platform config (`infra-config/fedora-bootc-fleet/…`) via `gitRef`s onto final paths
   (`/etc/spire`, `/etc/spiffe-helper`, `/etc/vault-agent`, `/etc/tmpfiles.d`,
   `/etc/otelcol/config.d/00-infra`).
2. Rootful FlightCTL `applications`: spire-agent, spiffe-helper, vault-agent,
   **node-exporter**, **otelcol**, **fetchit**.
3. Templated FetchIt config (`fetchit-config` inline) at `/home/owner/.fetchit/config.yaml` —
   fixed `quadlet` method only (**no ConfigReload**).
4. Telemetry demo: otelcol-contrib scrapes node_exporter + SPIRE, reads journal + audit,
   exports to **nop** sinks only. Owner OTel fragments cannot define exporters.

**Owners:**

- Workloads: `owners/<owner>/<app>/quadlet/` via FetchIt (rootless Podman, UID 1050).
- Optional OTel: `owners/<owner>/<app>/otel/` via Fleet `gitRef` →
  `/etc/otelcol/config.d/50-owner` (receivers / processors / pipelines only; sinks locked).

OS image: **Fedora 44** bootc (Podman 5.8.x — required by FetchIt Quadlet). Built via Shipwright;
golden refresher CronJob keeps the CDI `DataSource` current.

## Two flows, one repo

| Flow | Reads | Manages |
|------|-------|---------|
| Argo CD | `vms/` (`.chart/std-vm`), `platform/*` | KubeVirt VMs, SPIRE Certificate, enrollment Job + auto-approver, SPIRE registration, Repository + ResourceSync, OS build + golden `DataSource` |
| Flight Control `ResourceSync` | `fleets/` | Fleet(s) |
| Flight Control Fleet `gitRef` | `owners/<owner>/<app>/otel/` | Owner OTel fragments → `/etc/otelcol/…/50-owner` |
| FetchIt (on each VM) | `owners/<owner>/<app>/quadlet/` | Owner Quadlet workloads (rootless) |

## Layout

- `fleets/fedora-bootc-fleet.yaml`: Fleet (platform gitRefs + applications + FetchIt config).
- `infra-config/<fleet>/`: platform config fragments (including `otelcol/`) — not under `fleets/`.
- `platform/os-base-images/fedora/`: Fedora **44** Containerfile, Shipwright, golden refresher;
  bakes `/usr/libexec/org/otelcol-start.sh` and auditd.
- `platform/flightctl-bootstrap/`: Repository + ResourceSync, enrollment auto-approver.
- `platform/spire-registration/`: registers each std-vm SPIRE bootstrap Secret.
- `owners/<owner>/<app>/quadlet/`: owner workload bundles (FetchIt).
- `owners/<owner>/<app>/otel/`: optional collector fragments (Fleet gitRef; no exporters).
- `.chart/std-vm/`, `vms/`, `ci/`: as before.

## Everyday changes

- Bump OS: rebuild `platform/os-base-images/fedora`; golden CronJob refreshes the DataSource.
- Platform Spire/Vault/OTel config: edit `infra-config/fedora-bootc-fleet/`.
- Owner apps: add/edit/remove files under `owners/<owner>/<app>/quadlet/`.
- Owner scrapes/logs: add YAML under `owners/<owner>/<app>/otel/` (see
  [`infra-config/fedora-bootc-fleet/otelcol/README.md`](infra-config/fedora-bootc-fleet/otelcol/README.md)).
- New VM/app: copy `owners/…` and `vms/…`; set `name` / `fleet` / `owner` / `app`.

## Rollout (F44 + FetchIt)

1. Push; trigger Shipwright BuildRun for the F44 image; wait for golden refresher to repoint the DataSource.
2. Confirm Fleet `fedora-bootc-fleet` via ResourceSync; `flightctl delete fleet/vm-fleet-demo` if still present.
3. Recreate VMs from the new golden disk; enroll with `fleet=fedora-bootc-fleet`.
4. Verify:
   - SSH works; device Online.
   - FlightCTL applications: spire-agent / spiffe-helper / vault-agent / node-exporter / otelcol / fetchit Healthy (or progressing).
   - `owner` linger + `/run/user/1050/podman/podman.sock` present.
   - FetchIt logs show the owner `quadlet/` bundle applying; user systemd has the owner units.
   - Optional: add a second `.container` under that VM's `quadlet/` and confirm it appears without Fleet edits.
   - Optional: add an owner `otel/*.yaml` scrape; confirm otelcol starts (rejects owner `exporters:`).

## Caveats

- Argo CD kustomize needs
  `kustomize.buildOptions: --enable-helm --load-restrictor LoadRestrictionsNone`.
- FetchIt Quadlet requires Podman 5.x (why this image is F44, not F45/F46).
- Owner Git is trusted for that rootless Podman instance; method set is infra-fixed.
- Vault JWT `bound_subject` must allow
  `spiffe://etl7.ocp.rht-labs.com/fedora-bootc-fleet/workload` if auth fails against the demo role.
