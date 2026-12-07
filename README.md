# image-mode-fleet

GitOps configuration for bootc (image mode) VMs on OpenShift Virtualization, managed by
Argo CD (Kubernetes side) and Flight Control (guest OS side).

## Design: one fleet, per-VM owner config selected by labels

All VMs belong to a single Flight Control fleet (`fleets/vm-fleet.yaml`). The fleet template
delivers two things, both from this repo:

1. **Organization config** (`platform/org-config/` -> `/etc/org`), the same on every VM.
   The shared OS image is a thin Fedora 46 bootc source (`platform/os-image/`) with guest
   tools, virtiofs mount dirs for per-VM TLS material under `/var/run/secret/{flightctl,spire}`,
   and a FlightCTL config stub; **ImageBuild** (late binding) adds `flightctl-agent` and
   publishes the fleet release tag to Quay. See `platform/os-image/README.md`.
2. **Owner config** (`owners/<owner>/<app>/` -> `/etc/containers/systemd`). The path is
   templated from each device's `owner` and `app` labels, so every VM receives only its own
   Quadlets. A lifecycle hook (`/usr/libexec/org/apply-quadlets.sh`) reloads systemd and
   restarts them after each update.

VMs stay pets (each has its own owner and app), but OS version, organization config and
rollout policy are managed once for all of them.

## Two flows, one repo

| Flow | Reads | Manages |
|------|-------|---------|
| Argo CD | `vms/`, `platform/flightctl-bootstrap/` | KubeVirt VMs, disks, NICs, enrollment secret, Flight Control `Repository` + `ResourceSync` (bootstrap Job) |
| Flight Control `ResourceSync` | `fleets/` | The single `Fleet` |

## Layout

- `fleets/vm-fleet.yaml`: the fleet (OS image, org config, owner config, hooks, rollout policy).
- `platform/os-image/`: bootc source Containerfile, virtiofs layout, FlightCTL stub, disk wrap, hook script.
- `platform/imagebuild/`: Flight Control `ImageBuild` / `ImageExport` objects (applied by bootstrap Job).
- `platform/org-config/`: organization config files.
- `platform/flightctl-bootstrap/`: Repository + ResourceSync objects and the Argo CD hook Job.
- `owners/<owner>/<app>/`: the owner's Quadlet files (`*.container`, env files). Owners edit only this.
- `vms/<owner>/<app>/`: KubeVirt VM manifests (Argo CD ApplicationSet in `vms/appset.yaml`).
- `ci/`: layout checks and conftest policy.

Each VM needs labels `fleet=vm-fleet`, `owner=<owner>`, `app=<app>` on the Flight Control
device, set at enrollment (agent `default-labels` in the cloud-init enrollment config).

## Everyday changes

- Bump OS: change `platform/os-image/VERSION`, build and push the image, update the tag in `fleets/vm-fleet.yaml`.
- Change an app: edit files under `owners/<owner>/<app>/`.
- New app: copy an `owners/<owner>/<app>` and `vms/<owner>/<app>` directory, rename, adjust labels.

## Caveats

- Flight Control resolves the Git branch to a commit when it creates a template version, so any
  commit to `main` (including an owner change) is rolled out under the fleet's rollout policy to
  every device. Consider pinning `targetRevision` to a tag for platform changes.
- Owners' units are applied with a fleet-wide hook that restarts all owner Quadlet services on
  each update. Tighten that script if restarts of unchanged apps are a problem.
- Verify against your Flight Control version: templating in `gitRef.path`, the `hooks` schema,
  `ResourceSync` fields and the `default-labels` agent option. Items marked `TODO` need real values.
