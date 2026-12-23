# Working on image-mode VM fleets

This repository manages bootc VMs on OpenShift Virtualization. A **fleet** groups
VMs that share an OS, platform configuration and rollout policy. An **owner**
deploys applications to individual VMs. These are independent choices: an owner
can use multiple fleets, and a fleet can serve multiple owners.

## Before changing anything

- Identify the affected fleets, owners, VMs and controller. Prefer an overlay
  over a shared chart change for a single VM. Check all consumers of shared
  charts, images and scripts; do not assume the Fedora demo is the only fleet.
- Change Git sources, not generated manifests, live Devices or guest files.
  For diagnosis, use read-only checks. Confirm the target cluster and Flight
  Control context before live work. Do not deploy, restart, migrate, re-enroll,
  delete resources or write test data without authorization.
- Never stage, commit, amend or push unless explicitly requested in the current
  turn, including during BMAD workflows. Preserve unrelated working-tree changes.
- Keep real credentials, tokens, private keys and rendered secrets out of Git,
  logs and replies. Demo credentials are not defaults for new deployments.
- Use current manifests and scripts to resolve discrepancies with [README.md](README.md),
  `lesson-learned.md` and historical discussions. Java SPIFFE Helper is **not**
  the current design.

## Edit the source owned by the right controller

- **Argo CD** discovers `platform/*` and `vms/*/*` via their ApplicationSets.
  Use `platform/` for cluster services and `vms/` for VM lifecycle, hardware,
  networking and bootstrap. Both globs discover directories automatically;
  do not put scratch directories there. Preserve the narrow drift exceptions
  for assigned MACs, `runStrategy` and the golden DataSource's PVC pointer.
- **Flight Control** bootstrap in `platform/flightctl-bootstrap/` creates the
  Repository and ResourceSync. ResourceSync reads `/fleets` on `main`. Put only
  Fleet manifests there. Fleet applications manage platform Quadlets; `gitRef`
  delivers platform files and owner OTel/Vault fragments.
- **FetchIt** deploys `owners/<owner>/<app>/quadlet/` as one rootless workload
  bundle. Keep the engine, method, target path and socket selection under Fleet
  control. Do not enable `ConfigReload` or let both controllers own a unit.

## Add or change a fleet

1. Use an existing fleet unless the baseline or rollout policy must differ.
   For a new one, create `fleets/<fleet>.yaml` and `infra-config/<fleet>/etc/`.
   Match `metadata.name`, `spec.selector.matchLabels.fleet`, the VM's `fleet`
   value and the infrastructure `gitRef` path. Every managed VM must match
   exactly one Fleet. Overlapping selectors cause `MultipleOwners`, not a merge.
2. Mirror guest paths beneath each `gitRef` root: `etc/...` lands in `/etc/...`.
   Keep READMEs and unrelated files outside the delivered tree. The deployed
   renderer drops `gitRef.mountPath`; bootc's `/` is read-only. Use Fleet
   `inline` for label-templated file contents, not templates inside Git files.
3. Choose a compatible image and matching VM `image.dataSource`. For another
   OS baseline, check `platform/os-base-images/`, its Kustomization, build,
   golden refresher, DataSource names and Argo drift rules. Do not repoint a
   shared DataSource to an incompatible OS. Size the root disk for its source.
4. Set an explicit disruption budget and timeout. Account for dependent VMs,
   not just device count. For changes spanning delivery paths, make prerequisites
   available first, migrate consumers, then retire old paths. Plan a canary and
   rollback before changing existing fleet membership or OS versions.

**Image promotion:** Shipwright builds the Containerfile. Verify the built
digest, populated `BootcImage` PVC and ready CDI DataSource for new clones.
Pin Fleet `spec.template.spec.os.image` to the matching `@sha256:` reference,
not `:latest`; a reference mismatch can trigger a first-boot switch and reboot.
Existing guests upgrade via Flight Control, not by replacing their root disks.
Check the final image for `cloud-init`, `qemu-guest-agent`, the control-plane
compatible `flightctl-agent` and Podman after package changes. The current
FetchIt Quadlet method requires host Podman 5.7–5.x (Fedora 44 uses 5.8.x).
Revalidate compatibility before changing major versions. Pin the FetchIt engine
and helper to compatible digests.

## Add, move or retire a VM

- Create `vms/<owner>/namespace/` first. Verify the labeled Namespace and primary
  Layer2 UDN are ready before starting VMs. Use a distinct subnet and preserve
  DHCP, `l2bridge` and split DNS for `cluster.local`.
- Pair `vms/<owner>/<app>/kustomization.yaml` with `owners/<owner>/<app>/`.
  Follow [the PostgreSQL overlay](vms/petclinic/postgres/kustomization.yaml):
  render `.chart/std-vm` and `.chart/vault-jwt-role` once per VM. Match `name`,
  `owner` and `app` in both; set `fleet` explicitly on `std-vm`. Keep VM names
  unique across owners because aliases become Vault role names in `vault-admin`.
  One app directory represents one VM and can contain multiple Quadlets.
- Keep enrollment and SPIRE bootstrap separate. Mount read-only virtiofs Secrets
  at `/var/lib/secret/{flightctl,spire}`; `/var/lib/flightctl/certs` must remain
  writable for agent identity. Preserve the approver's VMI UUID and optional
  serial matching. Derive `fleet`, `owner`, `app` and `alias` from the VMI,
  not unverified request labels. Editing cloud-init does not reconfigure an
  already enrolled guest; plan the existing-device transition separately.
- Declare secondary storage in `dataDisks`. Keep serials unique after 20-character
  truncation. Infrastructure handles boot and hot-plug via `imf-data-disks` and
  udev; workloads bind-mount `/var/mnt/<name>` and never format disks. Verify the
  actual mount before database initialization. Quiesce writers before detach.
- Treat directory renames/removals as lifecycle operations. Check ApplicationSet
  finalizers, data retention and backups first. For workload removal, let FetchIt
  reconcile deleted units before removing its target. For VM replacement or
  retirement, identify stale Devices, EnrollmentRequests, SPIRE registrations
  and Vault roles by identity, not alias alone. Never assume cleanup is automatic.

## Guest and application contracts

- The Fedora Fleet runs SPIRE Agent, SPIFFE Helper and Vault Agent as rootless
  Quadlets with `runAs: infra` (UID 1100, linger enabled). `node-exporter`,
  `otelcol` and FetchIt stay rootful. FetchIt uses the `owner` Podman socket
  (UID 1050, linger enabled). Preserve canonical `/var/home/owner` paths,
  `root: false` and the fixed `quadlet` method. If the user manager is
  restarted, FetchIt's single-file socket mount may need rebinding.
- Keep virtiofs SPIRE bootstrap files root-only at `/var/lib/secret/spire`.
  Image unit `run-spire-bootstrap.mount` publishes an idmapped bind at
  `/run/spire/bootstrap` (`X-mount.idmap=b:0:1100:1`) for the rootless agent.
- `infra` and `owner` are numerically distinct. Named volumes stay local to each
  Podman store: `spiffe-svids` and `vault-secrets` are bind volumes onto
  `/run/secrets/spiffe` and `/run/secrets/app`. Infra owns those definitions:
  `/etc/containers/systemd/users/1100/` for `infra`,
  `/etc/containers/systemd/users/1050/` for `owner`, and
  `/etc/containers/systemd/spiffe-svids.volume` for rootful `otelcol`.
  Quadlets only mount the volumes.
- Put at least one `.container` at the bundle root. Use `Network=app.network`
  for a bundled network and `Volume=./init/...` for a relative file. Match
  Service ports to published guest ports. Check the image's UID and data path
  on upgrades. A bundle update may restart multiple workloads.
- For shared files specify writer, readers, host/container UID mapping, mode,
  SELinux labeling, readiness and reload behavior. Prefer directory mounts for
  replaced files. Avoid recursive `:U` or private `:Z` on shared secret trees.
  Named volumes are local to a Podman store; names alone cannot bridge users.
- Use native server-authenticated TLS for inter-VM traffic. Match Service DNS,
  SPIRE DNS SAN, client hostname and broker advertised address:
  `<app>.<owner>.svc.cluster.local`. Keep hostname and CA verification enabled.
  Match the exact SPIFFE ID `spiffe://<trust-domain>/vms/<owner>/<app>/<name>`
  to the Vault role's `boundSubject`. Preserve the helper's host UID selector
  (`unix:uid:1100`) unless changing attestation end to end. Keep
  `unix:uid:10002` only while `SPIFFE_HELPER_UID_LEGACY` is set.
- Mount `spiffe-svids.volume` read-only at `/run/secrets/spiffe` for consumers.
  Preserve `spiffe-consumers` and `GroupAdd=keep-groups` where required. Use
  `bundle.crt.pem` or the derived `svid-bundle.p12` for trust. Petclinic
  PostgreSQL maps UID 1050 to 999 and uses `svid-1050.key.pem` (0600). Keep
  the initial file checks, matched key/cert check, atomic publication and
  PostgreSQL `SIGHUP` reload in the rotation flow. Test fresh connections after
  rotation; changing a file need not refresh a JVM.
- Supply the `otel/` and `vault-agent/` trees referenced by the Fleet even when
  no owner settings are needed. [OTel](infra-config/otelcol.README.md) owners
  add receivers, processors and pipelines, never exporters or connectors.
  [Vault](infra-config/vault-agent.README.md) owners add templates only; render
  under `/run/secrets/app/` (bind volume `vault-secrets`). Infrastructure owns
  authentication and sinks.
- Use idempotent `etc/flightctl/hooks.d/afterupdating/` hooks for delivered
  config changes, systemd `.path` for runtime file changes and udev for devices.
  Discover Flight Control's generated unit names; do not hard-code a hash.

## Verify and report

Run applicable checks from the repository root:

```sh
./ci/check-layout.sh
conftest test fleets/ -p ci/policy
for d in vms/*/*; do
  kustomize build --enable-helm --load-restrictor LoadRestrictionsNone "$d" >/dev/null || exit 1
done
```

Render affected `platform/<component>` directories separately. Check changed
shell scripts with `bash -n`, Quadlets with the target Podman generator, and
merged OTel configs with the Fleet's collector image. Report skipped or failed
checks. `ci/policy/fleet.rego` still expects a tag and `org-spire` rather than
the Fedora Fleet's digest and `infra-config`; flag the mismatch rather than
reverting the working configuration to pass a stale check.

For requested live verification, distinguish local edits, pushed revision,
reconciliation and application behavior. Check Argo sync and VMI readiness,
Flight Control's desired/applied `renderedVersion` and `dependencySync` fingerprints,
then FetchIt logs and the owner's `systemctl --user` and `podman ps`. These
poll independently. Device `Healthy` covers platform apps, not owner services.

Test from the actual client network. Verify DNS, TLS trust and hostname,
plaintext rejection, non-fallback responses and collector ingestion. For
Petclinic check `pg_stat_ssl`; for Super Heroes subscribe to `/stats/winners`
and `/stats/team` and verify decoded events, not just `UP` or a WebSocket
upgrade. A persistent broker can outlive in-memory registry schemas. Report
what was observed, which fleet/VM it applies to and what remains unverified.
