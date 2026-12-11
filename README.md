# image-mode-fleet

GitOps configuration for bootc (image mode) VMs on OpenShift Virtualization, managed by
Argo CD (Kubernetes side) and Flight Control (guest OS side).

## Design: one fleet, per-VM owner config selected by labels

All VMs belong to a single Flight Control fleet (`fleets/vm-fleet.yaml`). The fleet template
delivers two things, both from this repo:

1. **Organization config** (`platform/org-config/` -> `/etc/org`), the same on every VM.
   The shared OS image (`platform/os-base-images/fedora/`) is Fedora 46 bootc with
   `flightctl-agent`, guest tools, and virtiofs mount dirs under
   `/var/run/secret/{flightctl,spire}`; agent config points at those paths (certs are not
   baked in). Built on-cluster via Shipwright or locally with podman; the bootc-volume-populator
   turns it into the golden root-disk `DataSource` that VMs clone.
2. **Owner config** (`owners/<owner>/<app>/` -> `/etc/containers/systemd`). The path is
   templated from each device's `owner` and `app` labels, so every VM receives only its own
   Quadlets. A lifecycle hook (`/usr/libexec/org/apply-quadlets.sh`) reloads systemd and
   restarts them after each update.

VMs stay pets (each has its own owner and app), but OS version, organization config and
rollout policy are managed once for all of them.

## Two flows, one repo

| Flow | Reads | Manages |
|------|-------|---------|
| Argo CD | `vms/` (via `.chart/std-vm`), `platform/*` (ApplicationSet `platform`) | KubeVirt VMs, SPIRE Certificate, FlightCTL enrollment Job (writes enrollment Secret), Flight Control `Repository` + `ResourceSync` (bootstrap Job), OS image build + golden root-disk `DataSource` |

| Flight Control `ResourceSync` | `fleets/` | The single `Fleet` |

## Layout

- `fleets/vm-fleet.yaml`: the fleet (OS image, org config, owner config, hooks, rollout policy).
- `platform/`: deploys `appset.yaml` (ApplicationSet `platform`), one Application `platform-<folder>` per subfolder.
- `platform/os-base-images/fedora/`: Fedora bootc Containerfile (agent baked in), Shipwright Build, golden-image `DataSource` + refresher CronJob.
- `platform/org-config/`: organization config files.
- `platform/flightctl-bootstrap/`: Repository + ResourceSync objects, the Argo CD hook Job, and the enrollment auto-approver CronJob (approves requests whose hardware UUID matches a running `std-vm` VM).
- `owners/<owner>/<app>/`: the owner's Quadlet files (`*.container`, env files). Owners edit only this.
- `.chart/std-vm/`: Helm chart that renders the VirtualMachine, SPIRE `Certificate`, and FlightCTL enrollment Job (Job creates the virtiofs Secret; no empty placeholder).
- `vms/`: deploys `appset.yaml` (ApplicationSet `fleet-vms`); each `vms/<owner>/<app>/` is a thin kustomize wrapper that invokes `std-vm` with per-VM values.
- `ci/`: layout checks and conftest policy.


Each VM needs labels `fleet=<fleet>`, `owner=<owner>`, `app=<app>` on the Flight Control
device, set at enrollment (agent `default-labels` in the cloud-init enrollment config). The
`fleet` value is required per VM and must match a Fleet's selector (today only `vm-fleet-demo`;
more fleets, e.g. per OS, can live side by side in `fleets/`).

## Everyday changes

- Bump OS: change `platform/os-base-images/fedora/VERSION` (and Shipwright Build output tag), rebuild, update `fleets/vm-fleet.yaml`.
- Change an app: edit files under `owners/<owner>/<app>/`.
- New app: copy an `owners/<owner>/<app>` and `vms/<owner>/<app>` directory, rename, and set `name` / `fleet` / `owner` / `app` in the VM kustomization `valuesInline`.


## Caveats

- Argo CD kustomize must render the shared chart with
  `kustomize.buildOptions: --enable-helm --load-restrictor LoadRestrictionsNone`
  so `vms/*/*/kustomization.yaml` can reach `.chart/std-vm`.

- Flight Control resolves the Git branch to a commit when it creates a template version, so any

  commit to `main` (including an owner change) is rolled out under the fleet's rollout policy to
  every device. Consider pinning `targetRevision` to a tag for platform changes.
- Owners' units are applied with a fleet-wide hook that restarts all owner Quadlet services on
  each update. Tighten that script if restarts of unchanged apps are a problem.
- Verify against your Flight Control version: templating in `gitRef.path`, the `hooks` schema,
  `ResourceSync` fields and the `default-labels` agent option. Items marked `TODO` need real values.
