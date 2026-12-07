---
title: 'FlightCTL-first Fedora bootc os-image + ImageBuild/Export to Quay'
type: feature
ticket: ''
created: '2026-12-07'
status: built
baseline_revision: '234eef45d78773bfaf8e734fc09ec085bb582410'
route: full
route_source: auto
risk: medium
review: quick
review_source: pinned
lenses_ran:
  - quick
review_loop_iteration: 0
context:
  - _bmad-output/initiative-gitops-image-mode-vm-fleets/initiative-gitops-image-mode-vm-fleets.md
  - _bmad-output/initiative-gitops-image-mode-vm-fleets/ownership-and-layout-baseline.md
  - _bmad-output/initiative-gitops-image-mode-vm-fleets/flightctl-cert-shape.md
---

<frozen-after-approval reason="human-owned intent — do not modify unless human renegotiates">

## Intent

**Traces:** R6 (ImageBuild/ImageExport); R7 partial (FlightCTL enrollment cert via virtiofs paths — not SPIRE SVID)

**Problem:** `platform/os-image` is a CentOS bootc stub with placeholder Quadlets. We need a FlightCTL-first cattle image on Fedora bootc with guest tools and virtiofs-oriented FlightCTL cert paths, published to Quay via ImageBuild/ImageExport. SPIRE/SPIFFE is deferred.

**Approach:** Thin custom `platform/os-image` on `quay.io/fedora/fedora-bootc:46` with qemu-guest-agent + sshd, tmpfiles/dirs for virtiofs mounts at `/var/run/secret/{flightctl,spire}`, and FlightCTL config stub pointing at `/var/run/secret/flightctl/{tls.crt,tls.key,ca.crt}` — **no** agent RPM in the Containerfile. Push that image to Quay as ImageBuild **source** (e.g. tag `org-base`); ImageBuild late-bind installs `flightctl-agent` → release tag; ImageExport qcow2; `Containerfile.disk` wraps for OCP Virt. ImageBuild/Export YAML under `platform/imagebuild/`, applied by the bootstrap Job.

**Success signal:** Source Containerfile builds Fedora 46 + guest tools + virtiofs path layout + FlightCTL file-path config; ImageBuild/ImageExport under `platform/imagebuild/` target Repository `registry` → `quay.io/raffaelespazzoli/image-mode-fleet`; no SPIRE agent stack in this change.

## Boundaries & Constraints

**Always:**
- Base image: `quay.io/fedora/fedora-bootc:46` (Decision 2026-12-07)
- Pipeline: thin custom source (**no** flightctl-agent RPM) → push Quay source tag → ImageBuild late-bind adds agent → ImageExport + `Containerfile.disk` (Decision 2026-12-07 / 1A)
- Common cattle image — no per-VM secrets baked in
- Virtiofs PEM names: `tls.crt` / `tls.key` (+ `ca.crt` when needed) (Decision 2026-12-07)
- Create mount-point dirs/tmpfiles for **both** `/var/run/secret/flightctl` and `/var/run/secret/spire` so VM templates can attach virtiofs Secrets; certs come from virtiofs, not from FlightCTL (Decision 2026-12-07 / 8A)
- Wire only FlightCTL `/etc/flightctl/config.yaml` to flightctl paths in this change; no SPIRE agent/config yet
- ImageBuild `binding.type: late` (OCP Virtualization)
- Destination: Repository `registry`, `destination.imageName: raffaelespazzoli/image-mode-fleet`
- ImageBuild/ImageExport live in `platform/imagebuild/` and are applied by the existing bootstrap Job (Decision 2026-12-07)
- Include `Containerfile.disk` pattern for wrapping exported qcow2 (Decision 2026-12-07)
- Remove placeholder `security-agent` / `log-forwarder` Quadlets (Decision 2026-12-07)

**Never:**
- SPIRE/SPIFFE/Vault/httpd guest stack in this change
- Baking per-VM private keys into the image
- Installing `flightctl-agent` in the source Containerfile (ImageBuild owns that layer)
- Expecting ImageBuild to accept a custom Containerfile
- Leaving CentOS bootc + example.org placeholder Quadlets in place

## I/O & Edge-Case Matrix

| ID | Scenario | Input / State | Expected Output / Behavior | Error Handling |
|----|----------|--------------|---------------------------|----------------|
| R6 | ImageBuild/Export applied | Bootstrap Job applies `platform/imagebuild/` | Late-bound ImageBuild from org-base source + qcow2 ImageExport to Repository `registry` | Failed status via `flightctl get`; no Git-stored ociAuth |
| Guest tools | Source image built | Fedora 46 + packages | `qemu-guest-agent` and `sshd` enabled in source (and thus in ImageBuild output) | Build fails if packages missing |
| R7-path | Virtiofs FlightCTL Secret mounted by VM template | `/var/run/secret/flightctl/tls.crt` + `tls.key` present | Agent config references those file paths | Agent retries until material usable |
| Mount | Virtiofs SPIRE Secret mounted by VM template | `/var/run/secret/spire/` mount point exists | Dir ready for later SPIRE stack; no agent yet | N/A this change |
| C7 | Shared image | No VM-specific PEMs in layers | Image identical across fleet VMs | N/A |

</frozen-after-approval>

## Code Map

- `platform/os-image/Containerfile` — rewrite: `FROM quay.io/fedora/fedora-bootc:46`; qemu-ga + sshd; tmpfiles/dirs for `/var/run/secret/{flightctl,spire}`; COPY FlightCTL config stub; **no** flightctl-agent install
- `platform/os-image/usr/share/containers/systemd/security-agent.container`, `log-forwarder.container` — **delete**
- `platform/os-image/usr/libexec/org/apply-quadlets.sh` — keep (fleet hook)
- `platform/os-image/etc/tmpfiles.d/virtiofs-secrets.conf` (or under `usr/...`) — recreate `/var/run/secret/{flightctl,spire}` on boot
- `platform/os-image/etc/flightctl/config.yaml` — file-path auth to virtiofs PEMs
- `platform/os-image/VERSION` — align with ImageBuild destination tag
- `platform/os-image/Containerfile.disk` — NEW: `FROM scratch` + ADD qcow2 → `/disk/`
- `platform/os-image/README.md` — NEW: push source tag, ImageBuild/Export, virtiofs contract, disk wrap
- `platform/imagebuild/imagebuild.yaml` — source = org-base tag under Repository `registry`; dest release tag; late bind
- `platform/imagebuild/imageexport.yaml` — `format: qcow2`, `imageBuildRef` → that ImageBuild
- `platform/flightctl-bootstrap/kustomization.yaml` — include imagebuild YAMLs in ConfigMap for Job apply
- `fleets/vm-fleet.yaml` — sync `os.image` with destination tag

## Tasks & Acceptance

**Execution:**
- [x] Delete placeholder org Quadlets under `platform/os-image/usr/share/containers/systemd/`
- [x] Rewrite `platform/os-image/Containerfile` (Fedora 46 + qemu-ga + sshd + both virtiofs mount dirs + FlightCTL config stub; no agent RPM)
- [x] Add tmpfiles + FlightCTL config files under `platform/os-image/`
- [x] Add `platform/os-image/Containerfile.disk` + README (source push → ImageBuild → Export → disk wrap)
- [x] Add `platform/imagebuild/imagebuild.yaml` + `imageexport.yaml`
- [x] Extend `platform/flightctl-bootstrap/kustomization.yaml` so the Job applies imagebuild objects
- [x] Align `VERSION` + `fleets/vm-fleet.yaml` with ImageBuild destination tag
- [x] Keep `apply-quadlets.sh`; drop empty systemd share dir if unused

**Acceptance Criteria:**
- R6: WHEN bootstrap applies `platform/imagebuild/`, the system shall create a late-bound ImageBuild whose source is the org-base image under Repository `registry`, destination `imageName` `raffaelespazzoli/image-mode-fleet`, and an ImageExport `format: qcow2` referencing that build
- Guest tools: WHEN the source Containerfile is built, qemu-guest-agent and sshd shall be enabled and flightctl-agent shall not be installed in that layer
- FlightCTL paths: WHEN the image is inspected, `/etc/flightctl/config.yaml` shall reference `/var/run/secret/flightctl/tls.crt` and `tls.key`
- Mount points: WHEN the image boots, tmpfiles shall ensure `/var/run/secret/flightctl` and `/var/run/secret/spire` exist for VM virtiofs mounts
- Scope: WHEN this change lands, the tree shall not contain SPIRE Quadlets or placeholder security-agent/log-forwarder units
- Disk wrap: WHEN following `platform/os-image` docs, `Containerfile.disk` shall wrap the exported qcow2 as a container disk

## Implementation Notes

- 2026-12-07: Implemented thin Fedora 46 source image, virtiofs tmpfiles for flightctl+spire, FlightCTL file-path config, `platform/imagebuild/` + bootstrap Job ConfigMap, fleet OS tag alignment. `Containerfile.disk` uses `--chown=107:107`. Live `podman build` / cluster ImageBuild not run (needs Quay `org-base` push first).
- 2026-12-07 review patches: corrected agent config keys; split bootstrap vs imagebuild apply; restored cloud-init+podman; updated fleet.rego + VM disk tags; README/org-config cleanup.

## Plan Change Log

## Review Triage Log

- 2026-12-07 quick: `ci/policy/fleet.rego` still requires `quay.io/example-org/image-mode-os:` while fleet uses `raffaelespazzoli/image-mode-fleet` — verdict: high — evidence: deny rule vs `fleets/vm-fleet.yaml` — route: patch
- 2026-12-07 quick: root `README.md` still documents security-agent/log-forwarder Quadlets under `/usr/share/containers/systemd` — verdict: medium — evidence: README lines vs deleted Quadlets — route: patch
- 2026-12-07 quick: C1 infra tools no longer baked — verdict: false — evidence: frozen Always removes placeholders and defers org tools to FlightCTL
- 2026-12-07 quick: `etc/flightctl/config.yaml` uses wrong key names (`client-certificate` vs `client-certificate-file`, nested `service.certificate-authority` vs `ca-file`) — verdict: high — evidence: upstream `installing-agent-offline.md` — route: patch
- 2026-12-07 quick: bootstrap Job may apply ImageBuild before Repository (lexical order in one `flightctl apply`) — verdict: medium — evidence: `job.yaml` copies all YAML then single apply — route: patch
- 2026-12-07 quick: enrollment-secret cloud-init would overwrite baked virtiofs config — verdict: medium — evidence: unchanged `vms/*/enrollment-secret.yaml` write_files — route: defer (Day-1 virtiofs VM wiring)
- 2026-12-07 quick: `cloud-init` package dropped while VMs use cloudInitConfigDrive — verdict: medium — evidence: old Containerfile installed it; new one does not — route: patch
- 2026-12-07 quick: `vms/*/vm.yaml` containerDisk still `example-org/image-mode-os-disk` — verdict: medium — evidence: four vm.yaml files vs new Quay path/README `-disk` tag — route: patch
- 2026-12-07 quick: baked config lacks `default-labels` — verdict: low — evidence: labels still expected via enrollment secret until virtiofs Day-1 — route: defer
- 2026-12-07 quick: `podman` not explicitly installed for Quadlets — verdict: medium — evidence: prior Containerfile installed podman; new one only qemu-ga+sshd — route: patch
- 2026-12-07 quick: `platform/org-config` still has security-agent/log-forwarder files — verdict: low — evidence: org-config files for deleted Quadlets — route: patch

## Design Notes

**Pipeline (1A):**
1. `podman build` `platform/os-image` → push `quay.io/raffaelespazzoli/image-mode-fleet:org-base` (or VERSION-derived source tag)
2. ImageBuild `source.imageTag: org-base` → `destination.imageTag: <VERSION>` + late bind (adds agent)
3. ImageExport qcow2 → fetch artifact → `Containerfile.disk` → push container disk

**Virtiofs contract:** VM templates mount K8s TLS Secrets at `/var/run/secret/{flightctl,spire}`; filenames `tls.crt`/`tls.key`/`ca.crt`. Certs are not provisioned by FlightCTL. SPIRE agent wiring is a later change; mount point only now.

**FlightCTL config stub (offline-install schema):**
```yaml
enrollment-service:
  server: https://api.apps.etl7.ocp.rht-labs.com
  authentication:
    client-certificate-file: /var/run/secret/flightctl/tls.crt
    client-key-file: /var/run/secret/flightctl/tls.key
    ca-file: /var/run/secret/flightctl/ca.crt
```

**Agent packaging:** RPM via ImageBuild only; no Quadlet.

**Post-review patches:** fleet.rego prefix; two-step bootstrap apply; cloud-init+podman in Containerfile; VM containerDisk tags; root README; org-config cleanup.

## Verification

**Commands:**
- `rg -n 'fedora-bootc:46|/var/run/secret/flightctl|/var/run/secret/spire|kind: ImageBuild|kind: ImageExport|Containerfile.disk' platform fleets`
- `rg -n 'flightctl-agent' platform/os-image/Containerfile` — expected: no match
- `test ! -e platform/os-image/usr/share/containers/systemd/security-agent.container`
- `test ! -e platform/os-image/usr/share/containers/systemd/log-forwarder.container`

**Manual checks:**
- ImageBuild source/dest tags and `imageName` match Repository `spec.repository`
- Bootstrap ConfigMap includes imagebuild YAMLs
- README documents source push + disk wrap
