# Lessons learned

Notes from bringing up GitOps image-mode VM fleets on OpenShift Virtualization
(`etl7`), with Flight Control for guest infra, FetchIt for owner Quadlets, SPIRE
identity, and native one-way TLS on every inter-VM connection.

These notes come from the working chats on this repo (Dec 2–19, 2026) and from
what the live 6-VM demo (`petclinic`, `superheroes`) actually required before
the stack stayed healthy.

The working architecture that survived:

- Argo CD owns Kubernetes objects (VMs, secrets, SPIRE registration, Shipwright).
- Flight Control owns the guest OS, platform Quadlets, and infra config.
- FetchIt owns owner Quadlets under `owners/<owner>/<app>/quadlet/`.
- SPIRE issues per-VM X.509 SVIDs; apps read `/run/secrets/spiffe` directly.

---

## 1. FetchIt Quadlets require Podman 5.x

FetchIt’s `quadlet` method documents **Podman 5.7 or newer within major version
5**. Podman 6 is unsupported for that method.

Fedora 45 and Fedora 46 bootc images ship Podman 6.x, so the fleet stayed on
**Fedora 44** (Podman 5.8.x). That is a platform constraint, not a preference:
moving the OS forward would break owner GitOps until FetchIt supports Podman 6.

Keep the helper image pinned by digest. The Quadlet helper runs the host’s
generator, so the host Podman version is the one that matters.

## 2. FetchIt has no owner-facing sync UI

Owners (and operators) cannot look at a FetchIt dashboard and see “Git commit
X is applied, these Quadlets are running.” Flight Control’s device view reports
platform applications (`fetchit`, `spire-agent`, `otelcol`, …). Owner workloads
live in the rootless user manager and do not appear as Flight Control apps.

In practice, sync status had to be reconstructed from:

- `fetchit` container logs (`Quadlet bundle reconciled successfully`)
- `systemctl --user status <unit>` as UID 1050
- `podman ps` under the owner user
- GitHub / Flight Control renderedVersion for infra files

FetchIt also does **not** continuously repair drift after a commit is recorded
as applied. A successful reconcile means “this Git revision was applied,” not
“the host still matches that revision.”

Until FetchIt (or Flight Control) exposes owner workload status, the demo needs
an explicit health check that walks user units, TLS handshakes, and app-level
flows. Device `Healthy` is not the same as “the owner stack works.”

## 3. Shared files between Quadlets are a first-class pattern, and Quadlets
barely model it

Almost every hard incident in this project was a **writer / reader** pair:

| Writer | Reader | What went wrong |
|--------|--------|-----------------|
| `spiffe-helper` writes PEM files into `/run/secrets/spiffe` | every TLS workload, `otelcol`, `imf-spiffe-derived` | UID/GID, group, SELinux, mount flags, first-boot races |
| `imf-spiffe-derived` writes `svid-1050.key.pem` and `svid-bundle.p12` in the same directory | PostgreSQL, JVM clients | strict key ownership, PKCS12 consumer expectations |
| infra `imf-data-disks` mounts `/var/mnt/<serial>` | owner Quadlets bind-mount the path | UID 1050 ownership, SELinux `:Z`, hot-plug |
| FetchIt installs Quadlet files under the owner config home | systemd user generator + containers | relative vs named volumes, bind-mount of a single file |
| Flight Control `gitRef` writes `/etc/otelcol/config.d/50-owner.yaml` | rootful `otelcol` | collector restart, schema of the receiver |

Quadlets are excellent at “one container, one unit file.” They do not give a
mature contract for:

- a shared runtime secret directory consumed by rootful infra and rootless owners
- file ownership that both the host user and an in-container UID can satisfy
- “wait until the writer has published a complete file set”
- reload when the writer rotates a file

We compensated with `GroupAdd=keep-groups`, `UserNS=keep-id`, chmod/chown in
`spiffe-derived.sh`, `ExecStartPre` file waits, systemd `.path` units, and
Flight Control `afterupdating` hooks. That works, but it is custom glue around
a missing primitive.

Two concrete Quadlet/Podman details that cost time:

- A `Volume=` source without a leading `/` or `./` is treated as a **named
  volume**. `Volume=init/...` therefore failed until the path was made
  explicitly relative (`./init/...`) or absolute.
- Binding a **single file** (FetchIt’s
  `/run/user/1050/podman/podman.sock`, Redpanda’s
  `/etc/redpanda/redpanda.yaml`) pins an inode. Restarting `user@1050.service`
  left FetchIt holding a deleted socket. `rpk` atomically `rename()`s
  `redpanda.yaml`, which fails with `EBUSY` on a bind-mounted file.

A more mature Quadlet story would look like: named shared volumes with declared
UID/GID/mode, directory mounts as the default for sockets and rotating files,
and a first-class “secret directory” type that reloads consumers. Until that
exists, spend design time on the writer/reader contract before writing the
container files.

## 4. PEM is the SPIFFE native format; many apps still want PKCS12 (or JKS)

SPIFFE Helper writes `svid.crt.pem`, `svid.key.pem`, and `bundle.crt.pem`.
PostgreSQL, Redpanda, OpenSSL, and Quarkus HTTP servers consume those PEMs
directly.

Several JVM clients did not:

- Quarkus REST clients on `rest-fights` take a PKCS12 truststore
  (`QUARKUS_REST_CLIENT_*_TRUST_STORE*`).
- Apicurio Registry v3 SerDe looks at the **JVM default** truststore
  (`javax.net.ssl.trustStore`), which is PKCS12/JKS in practice.
- Programmatic `ClientBuilder.newClient()` (villain REST client) also uses the
  JVM default truststore.

The workaround was a host script that builds `svid-bundle.p12` in place, plus
per-app env (`JAVA_OPTS_APPEND` with `-Djavax.net.ssl.trustStore=...`). Kafka
clients could take PEM (`SSL_TRUSTSTORE_TYPE=PEM`); gRPC locations could take
PEM (`SSL_TRUST_STORE=/run/secrets/spiffe/bundle.crt.pem`). Format support is
per library, so every new client needs an inventory of “PEM vs PKCS12 vs JVM
default.”

[java-spiffe-helper](https://github.com/spiffe/java-spiffe/blob/main/java-spiffe-helper/README.md)
is the SPIFFE-native answer for Java: it watches the Workload API, writes a
PKCS12/JKS **KeyStore** (private key + chain) and a separate **TrustStore**,
and refreshes both on SVID rotation. We did not introduce it. Reasons that
still matter:

- The user requirement was that every workload read **directly** from
  `/run/secrets/spiffe`, with derived artifacts also living there. The Java
  helper writes its own KeyStore/TrustStore paths and expects write access.
- PostgreSQL still needs a UID-owned `0600` PEM key (`svid-1050.key.pem`).
  Java stores do not help that workload.
- Non-Java servers (Postgres, Redpanda) already speak PEM.

A later design could keep PEM as the canonical directory and run
java-spiffe-helper (or a small sidecar per Java VM) only for Java consumers
that cannot take PEM. That would replace most of the PKCS12 half of
`spiffe-derived.sh`. Rotation callbacks into the JVM would still need app
cooperation; writing a new file is necessary and not always sufficient.

## 5. File changes and device add/remove need explicit event plumbing

Image-mode guests do not get a Kubernetes-style controller that watches every
secret and reloads every process. We had to wire several trigger styles:

| Event | Mechanism used | Why |
|-------|----------------|-----|
| SVID / CA rotation | `imf-spiffe-derived.path` (`PathChanged=`) | rebuild PKCS12 + UID-1050 key, then `SIGHUP` Postgres |
| Postgres TLS reload | `SIGHUP` to the rootless `postgres` process | Postgres re-reads `ssl_cert_file` / `ssl_key_file` |
| Quarkus server certs | `QUARKUS_HTTP_SSL_CERTIFICATE_RELOAD_PERIOD=5m` | Vert.x watches PEM files |
| Redpanda broker certs | PEM paths in `redpanda.yaml` | Redpanda reloads `cert_file` / `key_file` without restart |
| Apache Kafka (earlier) | restart / no native PEM reload | reason we switched the broker to Redpanda |
| Data disk add/remove | udev + `imf-data-disks-{add,remove}@` | cloud-init only covers first boot |
| Flight Control config update | `hooks.d/afterupdating/*.yaml` | restart FetchIt, re-run derived TLS, remount disks, DNS |
| First start before secrets exist | Quadlet `ExecStartPre` `test -s ...` | Postgres `initdb` and Redpanda must not start on empty cert files |
| Owner group membership | restart `user@1050.service`, then restart FetchIt | user manager caches supplementary groups; FetchIt bind-mounts the user Podman socket |

Apps that auto-reload PEMs (Quarkus HTTP, Redpanda) were much cheaper than
apps that need a signal or a restart. Choosing Redpanda over Apache Kafka was
driven by that reload behavior.

`PathChanged=` was the right systemd trigger for SVID files. `PathExists=` is
weaker for rotation because the path already exists. Hooks are the Flight
Control equivalent when the change arrives as a rendered config, not as a
filesystem inotify event.

---

## Other findings

### Split delivery paths have different clocks

Owner **Quadlets** arrive through FetchIt (Git poll, roughly every minute, plus
GitHub outages). Owner **OTel** and **Vault** fragments arrive through Flight
Control `gitRef`s (periodic git dependency sync, often several minutes). A
push can therefore update Quadlets while `50-owner.yaml` is still on the
previous commit, or the reverse. Operators need to know which path owns which
file before declaring “the deploy is done.”

### Flight Control `gitRef.mountPath` was dropped on device render

In this RHEM/Flight Control version, `mountPath` did not survive Fleet → Device
rendering. Files landed on read-only `/` under bootc. The durable pattern is
to store guest-absolute trees: `infra-config/<fleet>/etc/...` maps to `/etc/...`.

Keep non-Fleet YAML out of `fleets/`. ResourceSync parses that directory as
Fleet/catalog resources and failed when OTel YAML lived there.

### ImageBuild cannot take a custom Containerfile

Flight Control `ImageBuild` generates its own Containerfile. Baking
`flightctl-agent`, SPIRE bootstrap paths, the owner user, and SELinux policy
required a real Containerfile built with Shipwright on OpenShift, then a
golden `DataSource` refresh for new VM clones.

Pin the Flight Control **agent RPM** to the control-plane version. A 1.4.1
agent against a 1.3.2 server caused enrollment pain.

### Virtiofs secrets are read-only; the Flight Control agent writes a key

Enrollment/SPIRE bootstrap material can live on virtiofs. Flight Control still
writes `agent.key` / `agent.crt` under `/var/lib/flightctl/certs`, which must
be a writable directory. Mounting the enrollment secret over that directory
broke the agent. `/var/run` is tmpfs, so bootstrap secrets belong under
`/var/lib/secret/{flightctl,spire}` and are baked as empty mount points in the
image.

SELinux on virtiofs also blocked systemd `ConditionPathExists` until a small
local policy module allowed `init_t` to read those mounts.

### `dnf remove` on bootc can silently uninstall the platform

Removing `checkpolicy` without `--no-autoremove` pulled `cloud-init` and
`flightctl-agent` with it. SSH then asked for a password because the cloud-user
was never created. On image-mode guests, treat package removal as a
dependency graph change, and verify the resulting image still contains
cloud-init, the agent, and qemu-guest-agent.

### Pin the OS digest to the golden DataSource

A Fleet that tracks `:latest` while new VMs clone a golden PVC of the same
bits still triggered `bootc switch` and a first-boot reboot, because the tag
and the digest identity did not match `current.os.image`. Pinning
`os.image` to `@sha256:...` matching the golden DataSource skipped that
reboot.

### Rootless Podman, keep-id, and database images

Official Postgres/Redpanda images run as a non-root UID inside the container
(`999`, `101`). Rootless owner Quadlets need `UserNS=keep-id:uid=<container
uid>` so the data disk (`chown 1050`) and secret files appear with the UID the
process expects.

PostgreSQL refuses a private key unless the file is owned by the server UID
and mode `0600`. The reusable artifact is `svid-1050.key.pem` (named for the
host UID, not for Postgres).

Postgres 18 changed `PGDATA` layout relative to earlier official images.
Keeping `postgres:16` for Petclinic and fixing the mount was simpler than
chasing 18’s data directory.

`initdb` that starts before SPIRE files exist can leave a half-initialized
data directory (cluster present, `POSTGRES_DB` never created). Wait for the
secret files before first start.

### Rootless port publishing changes the client address

`otelcol` scraping `127.0.0.1:5432` appeared to Postgres as the VM’s UDN
address (`10.100.3.8`), because rootless publishing (`pasta` / slirp) rewrites
the source. `host` rules for loopback never matched, and `hostssl` rejected
the plaintext scrape. Collectors that scrape local published ports must use
TLS (and a hostname that matches the server cert), or `pg_hba` must account
for the rewritten source.

The OTel `postgresql` receiver on collector 0.140 also rejected
`server_name_override` (`field 'ServerName' not supported`). Hostname
verification had to come from connecting to
`postgres.petclinic.svc.cluster.local:5432` instead of `127.0.0.1`.

Always `otelcol validate` owner fragments against the **same collector image**
the fleet runs.

### Application fallbacks hide TLS failures

Super Heroes `rest-fights` returns “Fallback hero / villain / location” when a
downstream call fails. A `200` with fallback payload is **not** proof that
HTTPS or gRPC TLS worked. Verify with real character/location names, server
access logs, and `openssl s_client` (`Verify return code: 0`).

Lazy consumers are similar: `event-statistics` does not join Kafka until
**both** WebSocket paths (`/stats/winners` and `/stats/team`) have a client,
because the incoming channel is `broadcast=true`. Health can stay `UP` with
“no subscription yet.”

### In-memory registries and persisted brokers disagree after restart

Apicurio in this demo stored schemas in memory. Redpanda kept the `fights`
topic on disk. After Apicurio restarted, consumers failed Avro decode with a
registry 404 even though TLS and Kafka SSL were healthy. Either persist the
registry or treat schema re-registration as part of broker recovery.

### DNS on a primary L2 UDN is not the default cluster DNS path

Cross-VM names are `<app>.<owner>.svc.cluster.local` via a ClusterIP Service.
Guests on the UDN needed a NetworkManager dispatcher that sends
`*.cluster.local` to the DHCP-provided cluster DNS (`resolvectl`). SPIRE
entries also needed those DNS SANs so standard hostname verification works.
Amending SANs on existing SPIRE entries did not require VM reprovisioning.

### Live migration and enrollment leave stale identities

After restart/migration, VMs re-enroll. Old Flight Control devices,
EnrollmentRequests, and SPIRE entries remain until deleted. Auto-approval by
VM UUID is necessary for hands-off reprovision; cleanup of stale records is
still an operational step.

Some cluster nodes were unsuitable (Ingress VIP / scheduling). Live migration
off `dl380g9-9` was required after several boots. That is an environment
constraint worth documenting next to the fleet, not an app bug.

### Observability permissions on bootc

`otelcol` journal scraping needed collector ≥ 0.140 and enough capability
(`CAP_SYS_CHROOT`, `CAP_DAC_READ_SEARCH`) to read `/var/log/journal` without
`seccomp=unconfined`. Vault Agent needed the platform root CA as a file
(`ca_cert = "/etc/vault-agent/ca.crt"`), not an inline PEM in HCL.

Owner OTel fragments must not define exporters. The infra collector merges
`00-infra.yaml` and `50-owner.yaml`; sinks stay `nop` in this demo.

### Off-the-shelf images still need packaging work

“Use the official image” held for most Super Heroes services and Spring
Petclinic REST. Petclinic Angular UI still needed a rebuild/push. Kafka’s
official image did not meet the cert-reload requirement, which is why the
broker became Redpanda. Docker Hub rate limits pushed the Redpanda pull to
`mirror.gcr.io`.

Advertise Kafka/Redpanda listeners as the **Service DNS name**, not
`127.0.0.1` or the container hostname, or remote clients will fail after a
successful bootstrap.

### Two reconcilers, one host

Flight Control owns platform files and rootful Quadlets. FetchIt owns owner
Quadlets. Their paths must stay disjoint. FetchIt `ConfigReload` stays off so
owners cannot change method, `root: true`, or `targetPath` through Git. Infra
still has to restart FetchIt when Flight Control rewrites
`/home/owner/.fetchit/config.yaml`.

FetchIt is host administration: it mounts the owner Podman socket and the
Quadlet helper has broad host access. The trust boundary is “trusted Git +
fixed method,” not a sandbox.

### What “working” required as a verification bar

Handshake success (`TLSv1.3`, SPIRE CA, DNS SAN) was necessary and not
sufficient. The bar that finally held was:

1. Every inter-VM server presents the SPIRE SVID and rejects plaintext.
2. Every client uses the SPIRE CA from `/run/secrets/spiffe`.
3. Real application flows succeed (Petclinic owners list over JDBC TLS;
   Super Heroes fighters, location, narration, fight produce, schema
   registry, statistics consume).
4. Rotation/reload paths exist for cert files.
5. Collectors scrape over the same TLS rules as the apps.

---

## Implications for a write-up

The interesting story is less “we turned on TLS” and more **the missing
contracts** between image-mode VMs, Quadlets, SPIFFE files, and JVM apps:

1. Tooling version lock (FetchIt × Podman 5) can freeze the OS generation.
2. Owner GitOps without owner-visible status forces operators back to SSH.
3. Shared secret and data directories are the real Quadlet design problem.
4. SPIFFE PEMs are not a universal application interface; Java stores and
   Workload-API helpers still matter.
5. Rotation and hot-plug are event problems; each stack needed a different
   trigger (path unit, udev, hook, in-process PEM watch, `SIGHUP`).

Those five, plus the delivery-clock split between FetchIt and Flight Control,
are the lessons most worth putting in the article.
