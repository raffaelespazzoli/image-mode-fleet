# SPIFFE/SPIRE identity baseline (x509pop)

Load-bearing HOW context for distinct VM identities on a shared bootc image. Vault JWT secret delivery from the reference demo is **out of infra scope** (owners may configure it later).

## Intent

- One **common base image** for the fleet (OS + infra Quadlets + directory layout).
- Each VM gets a **distinct SPIFFE identity** via SPIRE **x509pop** node attestation (TPM/`tpm_devid` deferred).
- Flight Control registration/agent connection should authenticate using the VM’s **SPIRE X.509 SVID** (feasibility open — see Open questions on the initiative).
- Image build/export should use Flight Control **ImageBuild / ImageExport** rather than only manual podman + bootc-image-builder (as in the demo readme).

## Reference demo (source of technique)

Paths on the author’s machine (not in this repo):

| Area | Path |
|------|------|
| Bootc image + Quadlets + VM | `/home/rspazzol/git/virtualization-migration-factory-reference-implementation/clusters/etl7/overlays/spire-vault-demo` |
| Vault JWT trust (defer) | `.../clusters/etl7/overlays/vault-spire-trust` |
| SPIRE / ZTWIM control plane | `.../components/ztwim-instance` + `.../clusters/etl7/overlays/ztwim-instance` |

### Guest chain (x509pop only)

1. **Bootstrap leaf cert** (cert-manager `Certificate` → Secret) — unique per VM / demo namespace.
2. **Inject into guest** at first boot into `/etc/spire/bootstrap/agent.{crt,key}.pem`.
3. **spire-agent** Quadlet (`ConditionPathExists` on bootstrap cert) attests with NodeAttestor `x509pop`.
4. **spiffe-helper** Quadlet extracts X.509 SVID (+ JWT in the demo) under `/run/secrets/spiffe/`.
5. (Demo only) **vault-agent** / **httpd** — ignore for this initiative.

Image prepares users, dirs (`/etc/spire/bootstrap`, sockets, helper output), tmpfiles.d, SELinux, and Quadlets in the Containerfile — same pattern we want under Flight Control ImageBuild content.

### Current injection technique (demo — considered inelegant)

KubeVirt attaches the bootstrap Secret as a **virtio disk** with serial `SPIREBOOTCERT`, then **cloud-init `runcmd`** mounts `/dev/disk/by-id/virtio-SPIREBOOTCERT`, copies `tls.crt` / `tls.key` into `/etc/spire/bootstrap/`, sets ownership, umounts, restarts Quadlets.

### Candidate injection alternatives to explore

| Option | Idea | Notes |
|--------|------|--------|
| A. Keep Secret disk, drop mount script | Mount Secret volume via **virtiofs** at a fixed path (`/etc/spire/bootstrap` or `/mnt/bootstrap`) and point `agent.conf` at those files | Avoids CD-ROM serial + copy; virtiofs may limit live migration |
| B. cloud-init `write_files` only | Encode cert/key into cloud-init user-data from the Secret (or a rendered Secret) | No second disk; still cloud-init; careful with secret size / encoding |
| C. Ignition via ConfigDrive | First-boot write of bootstrap files | More natural on some immutable OS flows; bootc/RHEL fit needs validation |
| D. Sysprep / answer media | N/A for Linux bootc | Skip |
| E. Late-binding enrollment helper Job | Cluster Job writes material into guest via qemu-guest-agent / virtctl after boot | Operationally heavy; possible fallback |
| F. Early-bind bootstrap into disk image | Bake unique cert into image | Breaks “common base image”; reject for fleet cattle image |

**Desired guest flow (Decision 2026-12-06):**

1. Per-VM **leaf** Certificate Secret mounted via **virtiofs** (not CA private key; not CD-ROM + cloud-init copy).
2. **SPIRE agent** (x509pop) attests with that leaf and obtains identity; **spiffe-helper** (or equivalent) writes X.509 SVID under e.g. `/run/secrets/spiffe/`.
3. **FlightCTL agent** uses that **SVID** to register/connect to the FlightCTL control plane.

Base image must bake this chain the way `spire-vault-demo/image` does for SPIRE→helper→(vault): users/dirs/tmpfiles, `agent.conf`, Quadlets with `ConditionPathExists` / ordering, plus FlightCTL agent Quadlet/config pointing at the SVID paths once the FlightCTL side is proven.

### FlightCTL certificate requirements (verification against upstream)

Source: [certificate-architecture.md](https://github.com/flightctl/flightctl/blob/main/docs/user/references/certificate-architecture.md), `enrollment_auth.go`, `agent_auth.go`, `signer_device_enrollment.go`, `signer_device_management.go`.

FlightCTL does **not** accept “any client cert under a shared root.” It enforces **signer identity and attributes**:

| Stage | What FlightCTL checks | Implication for SPIRE SVID |
|-------|----------------------|----------------------------|
| Enrollment mTLS | Peer cert signer name == `DeviceEnrollmentSignerName` (e.g. `flightctl.io/enrollment` / bootstrap) | SVID is signed by SPIRE’s CA, not FlightCTL’s enrollment signer → **rejected** |
| Enrollment mTLS | Leaf maps to an **approved CSR** in FlightCTL (`CSRForLeaf`) | Even a chain-valid leaf needs FlightCTL CSR lifecycle |
| Post-enroll agent mTLS | Signer == `DeviceManagement` or `DeviceManagementRenewal` | SVID is not a management cert → **rejected** |
| Post-enroll agent mTLS | CN parses as **device fingerprint** (`DeviceFingerprintFromCN` + prefix); org ID extension | SPIFFE SVIDs use URI SAN / SPIFFE ID, different CN model |
| Crypto | ECDSA P-256/SHA-256, TLS 1.3+ documented for FlightCTL PKI | SPIRE may use RSA (demo uses rsa-2048); algorithm mismatch risk even if signer checks were relaxed |

Custom `flightctl-ca` still only documents signing **service** certs (API/UI/telemetry/imagebuilder). Client enrollment/management remain FlightCTL Client-Signer issued certs with the checks above.

**Verdict:** Desired step 3 (FlightCTL agent presents SPIRE SVID) is **blocked by FlightCTL’s signer/attribute model** as shipped. Shared PKI + virtiofs leaf remains correct for **SPIRE**. For FlightCTL, options are: (A) keep FlightCTL enrollment cert as a second credential (same virtiofs volume or second Secret), (B) build/bridge that exchanges SVID for FlightCTL enrollment/management material, (C) upstream FlightCTL change to accept SPIRE-issued clients — out of milestone unless scoped as a spike.

## ZTWIM cert-manager root CA (reference)

How `components/ztwim-instance` wires a cert-manager root into SPIRE:

```
selfsigned-bootstrap (ClusterIssuer, selfSigned)
  └── spire-root-ca (Certificate, isCA, 10y) → Secret spire-root-ca-secret
        │   (in zero-trust-workload-identity-manager; Reflector → cert-manager ns)
        └── spire-root-ca-issuer (ClusterIssuer, ca.secretName=spire-root-ca-secret)
              ├── SpireServer.spec.upstreamAuthority.certManager → issuerName: spire-root-ca-issuer
              └── VM x509pop leaf Certificates (e.g. spire-bootstrap-cert)
```

Files: `spire-cert-manager-ca.yaml`, `spire-server.yaml` (`upstreamAuthority.certManager`), overlay Jobs for x509pop server plugin. One root serves SPIRE UpstreamAuthority, x509pop CA bundle, and VM bootstrap leaves.

## Flight Control custom CA (same pattern, documented)

Per [Using a custom CA](https://github.com/flightctl/flightctl/blob/main/docs/user/installing/installing-service-on-kubernetes.md#using-a-custom-ca):

1. **Before** `helm install`, create a cert-manager `Certificate` named `flightctl-ca` with `isCA: true` and `secretName: flightctl-ca` in the FlightCTL install namespace (or create a TLS Secret `flightctl-ca` by hand).
2. Point `issuerRef` at any Issuer/ClusterIssuer — **including the same `spire-root-ca-issuer`**.
3. FlightCTL, if it finds Secret `flightctl-ca`, uses that CA to sign **service** certificates (API, UI, telemetry, imagebuilder) instead of generating a self-signed CA.

So yes: the ZTWIM “pass a cert-manager CA into the control plane” move is directly supported for FlightCTL/RHEM install.

**Decision 2026-12-06:** For now ZTWIM and RHEM keep **different root CAs** (shared org root deferred). `flightctl-ca` may still be cert-manager-issued; it need not use `spire-root-ca-issuer`.

Example shape (RHEM’s own issuer — not necessarily SPIRE’s):

```yaml
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: flightctl-ca
  namespace: flightctl   # install namespace
spec:
  isCA: true
  commonName: flightctl-ca
  secretName: flightctl-ca
  duration: 87600h
  issuerRef:
    name: rhem-root-ca-issuer   # separate from spire-root-ca-issuer for now
    kind: ClusterIssuer
    group: cert-manager.io
```

## Flight Control + SPIRE seam (feasibility)

**What shared custom CA gives us:** one org PKI root (or chain) for SPIRE UpstreamAuthority and FlightCTL control-plane service TLS — same technique as ZTWIM’s `upstreamAuthority.certManager`.

**What the docs do *not* claim:** that the agent may present a **SPIRE X.509 SVID** as its FlightCTL enrollment/management client cert. Stock enrollment still uses FlightCTL **DeviceEnrollment** / **DeviceManagement** signers for agent mTLS. Custom CA text is scoped to signing **service** certificates.

Target design the user wants:

1. ImageBuild/ImageExport produce the shared bootc (+ qcow2/container disk) with SPIRE + Flight Control agent Quadlets and paths for SVIDs.
2. Per-VM x509pop bootstrap → SPIRE agent → SVID on disk/socket.
3. Flight Control registration agent uses that **SVID** to establish the registration/agent connection.

Until proven, treat as architecture discovery layers:

| Layer | Status |
|-------|--------|
| Shared cert-manager root → SPIRE UpstreamAuthority + `flightctl-ca` | Supported (ZTWIM pattern + FlightCTL custom CA docs) |
| Agent mTLS with SPIRE SVID directly | Unproven; may need bridge or FlightCTL trusting SPIRE-issued client certs under that root |
| Softening: SPIRE for workload ID; FlightCTL keeps own enrollment cert under same root | Conservative fallback |

Recommend Winston spike: (1) install FlightCTL with `flightctl-ca` issued by `spire-root-ca-issuer`; (2) inspect whether enrollment/management certs chain to that CA; (3) test whether an SVID (or leaf issued by the same issuer) is accepted on the agent API.

## Mapping to initiative ownership

| Concern | Owner role |
|---------|------------|
| SPIRE server / x509pop CA / trust domain | Infra (platform) |
| Base image with SPIRE agent + FlightCTL agent Quadlets | Infra (ImageBuild) |
| Per-VM bootstrap Certificate + injection | Infra (Day-1 provision) |
| Vault JWT / app secret use of SVID | App owners (deferred) |
