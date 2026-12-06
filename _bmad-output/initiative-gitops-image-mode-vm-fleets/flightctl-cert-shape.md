# FlightCTL client certificate shape (for declarative reproduction)

Exploration notes: can we mint FlightCTL-acceptable enrollment/management certs with **cert-manager** or **SPIRE** so the whole path stays GitOps-declarative?

## Why this matters

Desired guest flow: virtiofs leaf → SPIRE SVID → FlightCTL agent uses SVID.  
Upstream FlightCTL auth does **not** trust “any leaf under shared root.” It classifies peer certs by a **signer-name extension** and enforces CN/CSR rules. To stay declarative we must either reproduce that shape outside FlightCTL’s CLI, or drive FlightCTL’s own CSR API from GitOps.

## Certificate chain (control plane)

```text
Flight Control Root CA (flightctl-ca, ~10y)     ← can be cert-manager-issued before Helm
└── Client-Signer CA (intermediate)
    ├── Device Enrollment leaf   (signer name flightctl.io/enrollment)
    ├── Device Management leaf   (signer name flightctl.io/device-enrollment)
    ├── Device Management Renewal
    └── Device Services client
```

**Decision 2026-12-06:** ZTWIM/SPIRE and RHEM/FlightCTL use **separate root CAs** for now; do not assume a shared org issuer between `spire-root-ca-issuer` and `flightctl-ca`.

Server TLS certs (API/UI/…) are separate; custom CA docs cover those. This note is about **agent client** certs.

Defaults from `internal/config/ca/ca.go`:

| Config field | Default |
|--------------|---------|
| `DeviceEnrollmentSignerName` | `flightctl.io/enrollment` |
| `DeviceManagementSignerName` | `flightctl.io/device-enrollment` |
| `DeviceManagementRenewalSignerName` | `flightctl.io/device-management-renewal` |
| `ClientBootstrapCommonName` | `client-enrollment` |
| `ClientBootstrapCommonNamePrefix` | `client-enrollment-` |
| `DeviceCommonNamePrefix` | `device:` |
| Key algorithm (docs) | ECDSA P-256 / SHA-256 |
| Client EKU | `ExtKeyUsageClientAuth` only |

## How FlightCTL recognizes “who signed this”

From `CAClient.PeerCertificateSignerFromCtx` (`internal/crypto/cert.go`):

1. Read peer leaf from TLS.
2. Read extension **OIDSignerName** = `1.3.6.1.4.1.99999.1.1` (ASN.1 string).
3. Look up that string in FlightCTL’s internal signer registry.
4. Enrollment middleware requires name == `DeviceEnrollmentSignerName`.
5. Agent middleware requires name == management or renewal signer.

So trust is **not** “chain to flightctl-ca alone.” Without the private OID extension value matching a registered signer name, auth fails even if the leaf is otherwise valid under the org root.

Other private OIDs (`internal/crypto/signer/common.go`):

| OID | Purpose |
|-----|---------|
| `1.3.6.1.4.1.99999.1.1` | Signer name string |
| `1.3.6.1.4.1.99999.1.2` | Org ID (UUID string; optional → default org) |
| `1.3.6.1.4.1.99999.1.3` | Device fingerprint (management certs) |

Issuance wrappers always inject signer-name (+ org ID) via `WithSignerNameExtension` / `WithOrgIDExtension` in the signer chain (`signer.go`).

## Enrollment leaf shape

| Attribute | Rule |
|-----------|------|
| CN | `BootstrapCNFromName`: allow exact `client-enrollment`, or already-prefixed name; else prefix → `client-enrollment-<name>` |
| EKU | ClientAuth |
| Algo | ECDSA P-256 expected by FlightCTL PKI |
| Ext OIDSignerName | `flightctl.io/enrollment` |
| Ext OIDOrgID | optional UUID |
| Validity | default ~1 year (`ClientBootstrapValidityDays` / enrollment expiry) |
| **API side** | Leaf digest must map to an **approved** `CertificateSigningRequest` in FlightCTL (`CSRForLeaf`); revoked/missing → deny |

`flightctl certificate request --signer=enrollment` is the supported way to create this material today (embedded or files).

## Management leaf shape (after enrollment)

| Attribute | Rule |
|-----------|------|
| CN | `device:<fingerprint>` with fingerprint length ≥ 16 |
| Ext OIDDeviceFingerprint | present (set at sign) |
| Ext OIDSignerName | `flightctl.io/device-enrollment` (or renewal name after rotate) |
| Issued only when | Peer presents a valid **enrollment** signer cert (bootstrap → management gate) |
| Rotation | Agent-managed via renewal signer; not a first-boot virtiofs concern |

## SPIRE X.509 SVID shape (contrast)

| Attribute | Typical SPIRE SVID |
|-----------|-------------------|
| Identity | URI SAN `spiffe://trust-domain/...` |
| CN | Often empty or not FlightCTL-prefixed |
| Signer OID `1.3.6.1.4.1.99999.1.1` | Absent |
| Issuer | SPIRE server CA (even if UpstreamAuthority shares org root) |
| Lifetime | Short (minutes–hours), rotated by SPIRE |
| FlightCTL CSR record | None |

**Conclusion:** A stock SPIRE SVID cannot satisfy FlightCTL enrollment/agent middleware without FlightCTL changes or a bridge that mints FlightCTL-shaped certs.

## Reproducing with cert-manager

**Feasible pieces**

- Shared root / `flightctl-ca` (documented).
- Leaf Certificate: ECDSA, `usages: [client auth]`, chosen CN (`client-enrollment-<vm>`).

**Hard / non-native pieces**

| Need | cert-manager today |
|------|--------------------|
| Embed OID `1.3.6.1.4.1.99999.1.1` = `flightctl.io/enrollment` | No first-class Certificate field for arbitrary private OIDs; would need a custom CSR (CertificateRequest + external issuer), cm-relloader hacks, or a small issuer controller that calls FlightCTL’s CA |
| Sign with FlightCTL **Client-Signer** key | That key lives in FlightCTL’s PKI (`client-signer`); cert-manager Issuer would need access to it (or duplicate CA — then signer registry still must accept the OID) |
| Create + approve FlightCTL CSR so `CSRForLeaf` succeeds | Outside cert-manager — needs FlightCTL API Job/operator |

So “Certificate CR in Git” alone is **not** enough for enrollment auth unless we also declaratively sync CSR state into FlightCTL and inject the private OIDs with a signer FlightCTL trusts.

## Reproducing with SPIRE

**Feasible pieces**

- Distinct per-VM identity after x509pop (already desired).
- Shared UpstreamAuthority with org root (already desired).

**Hard pieces**

- SPIRE will not emit FlightCTL signer-name OIDs or `client-enrollment-` / `device:` CN rules by default.
- X509-SVID customization is SPIFFE-oriented (URI SAN), not FlightCTL CSR registry.
- Short-lived SVIDs clash with enrollment cert expectations (~1y) and FlightCTL’s own management rotation.

SPIRE is the right engine for **workload/SPIFFE** identity; it is a poor drop-in issuer for FlightCTL enrollment leaves unless we add a custom SPIRE plugin / upstream FlightCTL trust path (out of band).

## Declarative options that remain viable

Ordered by “how declarative” vs “how invasive”:

1. **GitOps Job / controller (recommended exploration)**  
   Watch per-VM intent → call FlightCTL `certificate request` / CSR APIs → write Kubernetes Secret → virtiofs mount. Fully declarative from the user’s Git; FlightCTL remains source of truth for cert shape and CSR approval (auto-approve by labels already decided).

2. **cert-manager + custom External Issuer**  
   Issuer implementation talks to FlightCTL CA/CSR APIs and returns a leaf that already has OIDSignerName + CSR registration. Certificate CRs stay in Git; complexity moves into one reusable issuer.

3. **Duplicate shape with cert-manager only**  
   Only works if FlightCTL is patched/configured to trust leaves that lack its OID/CSR model (or we forge OIDs **and** somehow register CSRs). Treat as upstream collaboration spike, not milestone default.

4. **SPIRE SVID as FlightCTL client**  
   Requires FlightCTL to accept SPIFFE URI / alternate trust (C from earlier). Highest product change; keep as optional spike.

## Suggested spike checklist

- [ ] Dump a real enrollment leaf from `flightctl certificate request` (openssl x509 -text): CN, EKU, alg, extensions (confirm OID values on wire).
- [ ] Confirm `CSRForLeaf` binding (digest ↔ CSR name) for auto-approve-by-labels path.
- [ ] Prototype: Argo PostSync Job creates enrollment Secret per VM; virtiofs mount; agent enrolls.
- [ ] Evaluate External Issuer vs Job for “Certificate-like” DX in Git.
- [ ] Decide whether management cert stays FlightCTL-agent-issued only (likely yes).

## Mapping to initiative

- R5–R6 / SPIRE path: unchanged (virtiofs leaf + ImageBuild Quadlets).
- R7: revise after spike — likely “FlightCTL enrollment Secret is FlightCTL-shaped and GitOps-produced,” not “agent presents SPIRE SVID,” unless option 4 is chosen.
