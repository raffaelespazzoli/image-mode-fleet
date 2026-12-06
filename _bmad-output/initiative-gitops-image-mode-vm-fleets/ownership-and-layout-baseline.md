# Ownership and layout baseline (hypothetical scaffold)

Load-bearing HOW context for initiative *GitOps for image-mode VM fleets*. Requirements stay in the initiative ticket; this companion records the starting design the repo already sketches.

## Roles

| Role | Treats VMs as | Owns | Git boundary |
|------|---------------|------|--------------|
| Infra / platform | Cattle (one or more fleets) | OS image, org guest config, infra tools (e.g. security agent, log forwarder), fleet rollout policy, VM hardware lifecycle | Infra-owned paths / repos (`platform/`, `fleets/`, `vms/` in this scaffold) |
| App team / owner | Pets (few VMs) | Application deployment configuration (Quadlets and env) | Owner-owned path or separate repo (`owners/<team>/<app>/` stand-in here) |

The **owned Git path** is the ownership boundary. Milestone 1 uses in-repo `owners/<team>/<app>/` folders (Decision 2026-12-03). Separate owner repos stay a later option; keep the boundary shaped so that move stays possible.

**Milestone scale (Decision 2026-12-03):** 2 fleets, 2 teams, 4 VMs. Success measure: a customer stands up this structure in minutes by cloning the starting repo.

## Dual reconciliation flows (current scaffold)

| Flow | Reads (this repo) | Manages |
|------|-------------------|---------|
| Argo CD | `vms/`, `platform/flightctl-bootstrap/` | KubeVirt VMs, disks, NICs, enrollment secret; Flight Control Repository + ResourceSync bootstrap |
| Flight Control ResourceSync | `fleets/` | Fleet definition: OS image, org config, owner-config Git path, hooks, rollout / disruption budget |

Identity link: labels such as `fleet`, `owner`, and `app` on both the VM enrollment path and the Flight Control device so hardware and guest join the same logical machine. Enrollment approval is **auto-approved based on labels** (Decision 2026-12-04).

Control plane: Flight Control / Red Hat Edge Manager runs as a service on OpenShift (Helm chart / Software Catalog; OCP 4.19+ in current product docs). The managed VMs are guests on OpenShift Virtualization; the control plane is cluster-side, not inside those VMs. A RHEL RPM install path also exists upstream/product-wise but is out of path for this initiative.

## Current folder map

- `platform/os-image/` — bootc image; infra Quadlets baked read-only under `/usr/share/containers/systemd`
- `platform/org-config/` — fleet-wide org files delivered to guests
- `platform/flightctl-bootstrap/` — Repository / ResourceSync and Argo CD hook Job
- `fleets/vm-fleet.yaml` — single shared Fleet (OS, org config, label-templated owner path, hooks, disruption budget)
- `owners/<team>/<app>/` — owner Quadlets / env (pet config)
- `vms/<team>/<app>/` — VirtualMachine manifests + enrollment secret; ApplicationSet under `vms/appset.yaml`
- `ci/` — layout checks and policy gates (e.g. conftest) so rendered/declared fleets keep org baseline

## Settled design lean (from conversation)

1. Prefer **one (or few) fleets** for shared OS/org baseline and rolling updates, not fleets-of-one per app.
2. Deliver owner Quadlets via **label-templated Git path** on the fleet template when the Flight Control version supports it.
3. Defer **fetchit** unless native Git delivery cannot give owners an independent cadence.
4. Keep infra tools in the **image** (strongest non-removal guarantee); site-specific org settings via fleet org-config.

## Known scaffold TODOs (not initiative requirements)

- Confirm Flight Control accepts device-label templates in `gitRef.path`
- Confirm hooks schema and ResourceSync fields for the deployed version
- Replace placeholder registries, URLs, and enrollment material
- Pin platform revisions carefully so owner commits do not unintentionally start fleet-wide template versions
