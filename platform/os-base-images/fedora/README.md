# Fedora OS base image

Fedora **44** bootc with `flightctl-agent`, guest tools, Podman **5.8.x** (FetchIt Quadlet),
NetworkManager (DHCP on primary L2 UDN), `xfsprogs`/`e2fsprogs` (data-disk format),
and virtiofs-oriented FlightCTL config (`/var/lib/secret/flightctl/{tls.crt,tls.key,ca.crt}`).
Enrollment certs are not baked in; agent identity uses `/var/lib/flightctl/certs`.

## Local build

```bash
VERSION="$(tr -d '\n' < VERSION)"
IMG="quay.io/raffaelespazzoli/image-mode-fleet:${VERSION}"
podman build -t "${IMG}" -f Containerfile .
podman push "${IMG}"
```

## OpenShift (Shipwright)

The `Build` CR `os-base-fedora` is applied by Argo Application `platform-os-base-images`. It pushes with
Secret **`registry-credentials`** in `edge-manager` (same secret the FlightCTL bootstrap Job uses).

Once per cluster / secret (Shipwright requirement):

```bash
oc -n edge-manager annotate secret registry-credentials \
  build.shipwright.io/referenced.secret=true --overwrite
```

Start a build:

```bash
oc -n edge-manager create -f shipwright-buildrun.yaml
oc -n edge-manager get buildrun -w
```

Keep `fleets/fedora-bootc-fleet.yaml` `os.image` on the same tag as `VERSION` / Build output.

## Users

- Spire/Vault (UIDs 10001–10004): rootful FlightCTL applications.
- `owner` (UID/GID **1050**): linger enabled, user `podman.socket` enabled; FetchIt deploys
  owner Quadlets here (rootless). Config: `/home/owner/.fetchit/config.yaml` (from Fleet).

## Golden root disk

`golden-image.yaml` runs CronJob `golden-image-refresher` (every 10 minutes) in
`openshift-virtualization-os-images`. It runs `refresh-golden-image.sh`, which:

1. Resolves the current digest of `quay.io/raffaelespazzoli/image-mode-fleet:latest`.
2. If it is new, creates `BootcImage` + PVC `image-mode-fleet-fedora-<digest12>` (bootc-volume-populator).
3. Once that PVC is `Bound`, points `DataSource/image-mode-fleet-fedora` at it.
4. Deletes older golden PVCs/BootcImages, keeping the newest `KEEP` (default 2).

`std-vm` VMs clone that DataSource, so a rebuild of `:latest` reaches **new** VMs with no Git
change. Existing VMs keep their disk (delete the VM's root DataVolume / recreate the VM to re-clone).
Argo ignores `DataSource` `spec.source.pvc.name`, which the CronJob owns.

Force a refresh now:

```bash
oc -n openshift-virtualization-os-images create job --from=cronjob/golden-image-refresher refresh-now
```

## Container disk (manual, optional)

Convert bootc → qcow2 with `bootc-image-builder`, then:

```bash
VERSION="$(tr -d '\n' < VERSION)"
DISK="quay.io/raffaelespazzoli/image-mode-fleet:${VERSION}-disk"
podman build -t "${DISK}" -f Containerfile.disk .
podman push "${DISK}"
```

## Virtiofs TLS contract

| Mount path | Filenames | Purpose |
|------------|-----------|---------|
| `/var/lib/secret/flightctl` | `tls.crt`, `tls.key`, `ca.crt` | FlightCTL enrollment (RO Secret) |
| `/var/lib/secret/spire` | `tls.crt`, `tls.key`, `ca.crt` | SPIRE x509pop bootstrap (RO Secret) |

`/var/lib/flightctl/certs` is **not** a virtiofs mount — the agent writes `agent.key` /
`agent.crt` there.

## Runtime directories and SELinux

- Persistent trees (`/var/lib/secret/…`, `/var/lib/flightctl/certs`, `/var/lib/spire/…`,
  `/etc/spire`, `/etc/otelcol/…`, home trees) are created in the Containerfile.
- App ephemeral dirs under `/run` (SPIRE sockets, SPIFFE SVIDs, vault token) are created by each
  Quadlet via systemd `RuntimeDirectory=` (see Fleet applications).
- Owner rootless Podman uses `/run/user/1050` from linger + `user@1050.service`.
- SELinux module `org_virtiofs_secrets` (built into the image, installed on first boot by
  `org-selinux-modules.service`) allows systemd (`init_t`) to read virtiofs-mounted TLS material
  so `ConditionPathExists` on `/var/lib/secret/spire/tls.crt` works.
