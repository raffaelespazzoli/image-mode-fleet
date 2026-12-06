---
tracker_id: ""
type: initiative
title: "Infra and app teams drive image-mode VM fleets from Git with Day-1 lifecycle, Day-2 guest updates, SPIFFE identities, ownership boundaries, and rolling fleet changes"
parent: none
sources:
  - conversation.md
  - README.md
companions:
  - _bmad-output/initiative-gitops-image-mode-vm-fleets/ownership-and-layout-baseline.md
  - _bmad-output/initiative-gitops-image-mode-vm-fleets/spiffe-identity-baseline.md
  - _bmad-output/initiative-gitops-image-mode-vm-fleets/flightctl-cert-shape.md
after: []
risk: high
---

# GitOps for image-mode VM fleets

## Description

Platform and application teams need a GitOps way to run bootc (image-mode) VMs on OpenShift Virtualization: create and reshape machines from Git, keep guest OS and shared infra tools current under controlled fleet rollouts, give each VM a distinct SPIFFE/SPIRE identity on a shared base image, and let app owners change only their application deployment config from a Git ownership boundary they control. This initiative turns the Dec 2–4 feasibility conversation, the SPIRE reference demo technique, and the high-level Day-1 / Day-2 / separation / rollout / identity requirements into a buildable backlog, starting from the hypothetical layout already in this repository.

## Outcome

A customer can stand up this GitOps structure in minutes by cloning the starting repo, then infra teams operate VM fleets as cattle and app teams operate their VMs as pets for application config — covering Day-1 lifecycle, Day-2 guest updates, distinct SPIFFE identities, and rolling infra changes, without blurring ownership.

## Requirements

- R1 (conversation Day-1; user HL-2): Operators can provision and unprovision VMs, and change VM shape (memory, CPU, disks, networks), by changing Git so the cluster reflects the desired hardware state.
- R2 (conversation Day-2 OS/org; user HL-3 OS; user HL-5): Infra operators can update guest OS version/patches and fleet-wide organization guest configuration from Git, and those changes roll out across a fleet under a controlled disruption policy rather than updating every VM at once.
- R3 (conversation owner config; user HL-3 apps; user HL-4.b; Decision 2026-12-03): App owners can change application deployment configuration and redeploy for the VMs they own by pushing to a Git ownership boundary they control; milestone 1 uses in-repo owner folders, while the boundary stays shaped so separate owner repos remain a later option.
- R4 (user HL-1; user HL-4.a–4.b; conversation ownership model; Decision 2026-12-03 scale): The system supports infra-managed fleets (shared OS baseline and infra-level tools common across the fleet) alongside app-owner-managed pet configuration, with the owned Git path as the ownership boundary; first milestone targets 2 fleets, 2 teams, and 4 VMs.
- R5 (user 2026-12-04; SPIRE demo): VMs that share a common base image each obtain a distinct SPIFFE identity via SPIRE using **x509pop** attestation (not TPM for this initiative).
- R6 (user 2026-12-04): Infra can produce that common base image (with SPIRE agent paths/Quadlets and related guest layout) using Flight Control **ImageBuild** / **ImageExport** primitives.
- R7 (user 2026-12-04): The guest runs Quadlets for the identity chain and the Flight Control registration agent, and the Flight Control registration/agent connection authenticates using the VM’s SPIRE-issued X.509 SVID.
- R8 (user 2026-12-04): Per-VM SPIRE x509pop bootstrap credential material is provisioned by a mechanism cleaner than the reference demo’s Secret-as-CD-ROM + cloud-init copy script; the preferred mechanism is chosen after options are compared.

## Constraints

- C1 (user HL-4.a; conversation org baseline): Infra-mandated guest baseline (OS image policy and infra-level tools such as a security agent or log forwarder) applies across the fleets infra owns and must remain enforceable so app owners cannot remove it.
- C2 (user HL-4.b): App owners must be able to own and change only their application deployment configuration without needing infra-team merge rights on infra-owned content; the ownership boundary is the repo (or an owned path that can become a repo).
- C3 (user HL-5; conversation rollout): Fleet-wide infra changes must support rolling rollout with a disruption budget (or equivalent controlled availability), not an all-at-once update of every VM in the fleet.
- C4 (conversation; README): Day-1 hardware and Day-2 guest concerns stay split across their control planes, linked by a stable identity convention (labels that join a VM to its fleet/owner/app), so neither side silently drifts from Git.
- C5 (user 2026-12-04): Node attestation for this initiative is **x509pop only**; `tpm_devid` / TPM paths are out of scope.
- C6 (user 2026-12-04): Vault-via-SPIFFE secret delivery is owner-configurable and out of infra milestone scope (observe the demo pattern; do not require it for done).
- C7 (user 2026-12-04): Distinct identity must not require a unique base image per VM — the cattle image stays common.

## Done when

1. A customer clones the starting repo and can stand up this structure in minutes (documented path; no bespoke redesign required to match the intended layout).
2. The working demo runs at the affordable scale: **2 fleets, 2 teams, 4 VMs**.
3. A new VM can be provisioned end-to-end from Git (hardware present; guest auto-enrolled into the correct fleet by labels with owner/app identity) and removed without leaving an orphaned guest registration.
4. A shape change (memory, CPU, disk, or network) declared in Git is reflected on the target VM(s).
5. An infra-owned OS or org-config change declared in Git rolls out across a multi-VM fleet under the configured disruption policy, with progress and failure visible.
6. An app-owner config change pushed only under that owner's in-repo folder updates that owner's VMs' application deployment without changing infra-owned fleet baseline content.
7. Two VMs from the same base image show **different** SPIFFE IDs after x509pop attestation; SPIRE agent + helper Quadlets are present from the ImageBuild-produced image.
8. Flight Control registration/agent traffic for a VM is established using that VM’s SPIRE X.509 SVID (or an approved documented bridge if direct SVID mTLS is impossible — recorded as a dated Decision).
9. Bootstrap x509pop material is injected by the chosen alternative to Secret-CD-ROM + cloud-init copy, documented in the starting repo.

## Boundaries

- In scope: GitOps for image-mode VMs on OpenShift Virtualization; Day-1 lifecycle; Day-2 OS/org and app guest config; SPIFFE/SPIRE x509pop distinct identity on a shared image; ImageBuild/ImageExport for the base image; Flight Control agent Quadlets wired to SPIRE SVID; cleaner bootstrap-cert injection; infra vs app ownership; rolling fleet changes; evolving the existing hypothetical repo layout; first milestone at 2 fleets / 2 teams / 4 VMs; owner ownership via in-repo folders.
- Out of scope for milestone 1: TPM/`tpm_devid`; Vault JWT secret chain as a required deliverable; wiring separate external owner repositories (keep the folder boundary compatible for later); replacing OpenShift Virtualization; building a general-purpose multi-tenant PaaS; non-Quadlet app packaging as the primary owner path; commercial support guarantees for upstream tools.
- Touch point: Existing repo scaffold (`platform/`, `fleets/`, `owners/`, `vms/`, `ci/`) — starting layout and ownership sketch; owner: to be assigned across epics when sliced.
- Touch point: Flight Control enrollment / device identity — required for Day-1 join and Day-2 targeting; owner: Day-1 / identity epics when sliced.
- Touch point: SPIRE / ZTWIM control plane and x509pop CA — required for distinct VM identity; owner: identity epic when sliced.
- Must not change: App owners must not gain a path to remove or override infra-mandated baseline tools; infra must not need to edit owner app content to roll OS/org changes; base image remains shared across VMs.
- Tracer path (expected): bootstrap GitOps + SPIRE → ImageBuild common image → provision VM with distinct bootstrap identity → SPIRE attest → Flight Control enroll via SVID → rolling OS/org update → owner app config → unprovision/decommission cleanly.

## References

- source — [conversation.md](conversation.md) (feasibility, Day-1/Day-2 mapping, ownership debate, single-fleet decision, layout iterations)
- source — [README.md](README.md) (current single-fleet + label-selected owner config design)
- companion — [_bmad-output/initiative-gitops-image-mode-vm-fleets/ownership-and-layout-baseline.md](_bmad-output/initiative-gitops-image-mode-vm-fleets/ownership-and-layout-baseline.md) (HOW mapping of cattle/pets, dual flows, and current folders)
- companion — [_bmad-output/initiative-gitops-image-mode-vm-fleets/spiffe-identity-baseline.md](_bmad-output/initiative-gitops-image-mode-vm-fleets/spiffe-identity-baseline.md) (SPIRE x509pop technique, demo paths, bootstrap injection options, FlightCTL↔SPIRE seam)
- companion — [_bmad-output/initiative-gitops-image-mode-vm-fleets/flightctl-cert-shape.md](_bmad-output/initiative-gitops-image-mode-vm-fleets/flightctl-cert-shape.md) (FlightCTL client cert attributes, OID signer extension, cert-manager/SPIRE declarative reproduction options)
- reference — `/home/rspazzol/git/virtualization-migration-factory-reference-implementation/clusters/etl7/overlays/spire-vault-demo` (bootc + Quadlets + VM injection demo)
- reference — `/home/rspazzol/git/virtualization-migration-factory-reference-implementation/components/ztwim-instance` (SPIRE/ZTWIM control plane)
- reference — `/home/rspazzol/git/virtualization-migration-factory-reference-implementation/clusters/etl7/overlays/ztwim-instance` (x509pop setup Job)

## Notes

- Assumption: Argo CD reconciles the Kubernetes/VM hardware side (VirtualMachine, disks, NICs, enrollment/bootstrap secrets) from Git against OpenShift Virtualization.
- Assumption: Flight Control reconciles guest OS image, organization config, and fleet rollout policy from Git (via ResourceSync / Fleet definitions), and ImageBuild/ImageExport produce the shared bootc/disk artifacts.
- Assumption: Owner application config is delivered as Quadlets into the guest via in-repo `owners/<team>/<app>/` folders for milestone 1.
- Assumption: The current tree is a hypothetical baseline to evolve; it is not production-validated against a live Flight Control or Argo CD instance.
- Assumption: The spire-vault-demo pattern (dirs + Quadlets + x509pop bootstrap) is the technique to adapt; Vault pieces are deferred.
- Decision: 2026-12-02 — Prefer one (or few) shared fleets for OS/org baseline and rollout, with per-VM owner config selected by device labels, not fleets-of-one per app.
- Decision: 2026-12-02 — Prefer Flight Control label-templated Git path for owner config first; consider fetchit only if native delivery cannot meet owner cadence.
- Decision: 2026-12-03 — Success measure: a customer sets up this structure in minutes by cloning the starting repo.
- Decision: 2026-12-03 — Milestone scale: 2 fleets, 2 teams, 4 VMs.
- Decision: 2026-12-03 — Internal owner folders are enough for now; separate owner repos deferred.
- Decision: 2026-12-04 — Flight Control enrollment is auto-approved based on labels (no manual approve per VM for the happy path).
- Decision: 2026-12-04 — SPIRE attestation scope is x509pop only; TPM deferred; Vault owner-side.
- Assumption: Flight Control / Red Hat Edge Manager control plane is installed on an OpenShift cluster (Helm / Software Catalog); RHEL RPM install exists as an alternate host but is not the path for this initiative.
- Decision: 2026-12-06 — Preferred injection is **virtiofs** of a per-VM leaf TLS Secret (not CD-ROM + cloud-init copy; never the CA private key).
- Decision: 2026-12-06 — Desired guest flow: virtiofs leaf → SPIRE x509pop → SVID on disk → FlightCTL agent uses SVID to register/connect; bake SPIRE+helper+FlightCTL agent Quadlets/paths into the base image (pattern from spire-vault-demo/image).
- Source conflict: Desired R7 (FlightCTL uses SPIRE SVID) vs FlightCTL upstream — peer certs are classified by private OID **signer name** `1.3.6.1.4.1.99999.1.1`, must match DeviceEnrollment/DeviceManagement signers, enrollment needs an approved FlightCTL CSR, management CN = `device:<fingerprint≥16>`. Stock SPIRE SVIDs and plain cert-manager leaves do not carry that shape.
- Direction: 2026-12-06 — Explore reproducing FlightCTL cert shape **declaratively** (cert-manager and/or SPIRE) because the target is fully declarative GitOps; spike documented in `flightctl-cert-shape.md`.
- Open question: For declarative FlightCTL enrollment material, prefer (1) GitOps Job/controller calling FlightCTL CSR APIs → Secret → virtiofs, (2) cert-manager External Issuer that wraps FlightCTL, or (3) upstream FlightCTL accepting SPIRE/SPIFFE clients?
- Decision: 2026-12-06 — For now **ZTWIM (SPIRE) and RHEM (FlightCTL) use different root CAs**; a shared org root between them is deferred.
- Assumption: FlightCTL/RHEM can still use its own custom CA via `flightctl-ca` before install ([custom CA docs](https://github.com/flightctl/flightctl/blob/main/docs/user/installing/installing-service-on-kubernetes.md#using-a-custom-ca)); that CA need not be the same issuer as SPIRE’s `spire-root-ca-issuer`.
- Parked: Full Vault JWT secret-delivery chain from the reference demo — owners may adopt later.
