# Image-mode fleet OS image (source → ImageBuild → export → container disk)

Thin **source** bootc image for a shared cattle fleet. The Flight Control agent is **not** installed here; `ImageBuild` with late binding adds `flightctl-agent` and pushes the release tag.

## Pipeline (1A)

1. **Build and push the source image** (tag `org-base` on the fleet repository):

   ```bash
   VERSION="$(tr -d '\n' < VERSION)"
   SRC="quay.io/raffaelespazzoli/image-mode-fleet:org-base"
   podman build -t "${SRC}" -f Containerfile .
   podman push "${SRC}"
   ```

2. **ImageBuild / ImageExport** — apply `platform/imagebuild/` (included in the Flight Control bootstrap Job). That creates a late-bound build from `org-base` → destination tag matching `VERSION`, then exports `qcow2`.

   ```bash
   flightctl get imagebuild image-mode-fleet-build
   flightctl get imageexport image-mode-fleet-export
   ```

3. **Download qcow2** when export completes:

   ```bash
   flightctl download imageexport/image-mode-fleet-export -o disk.qcow2
   ```

4. **Container disk** for OpenShift Virtualization:

   ```bash
   VERSION="$(tr -d '\n' < VERSION)"
   DISK="quay.io/raffaelespazzoli/image-mode-fleet:${VERSION}-disk"
   podman build -t "${DISK}" -f Containerfile.disk .
   podman push "${DISK}"
   ```

   `Containerfile.disk` sets ownership to UID/GID 107 (KubeVirt qemu). If your cluster still rejects the disk, use Flight Control’s two-stage wrap from the [building docs](https://github.com/flightctl/flightctl/blob/main/docs/user/building/building-images.md#red-hat-openshift-virtualization).

## Virtiofs TLS contract

VM templates mount Kubernetes TLS Secrets via virtiofs:

| Mount path | Filenames | Purpose |
|------------|-----------|---------|
| `/var/run/secret/flightctl` | `tls.crt`, `tls.key`, `ca.crt` | Flight Control enrollment (see `/etc/flightctl/config.yaml`) |
| `/var/run/secret/spire` | (reserved) | SPIRE x509pop bootstrap — mount point only in this milestone |

Certs are **not** baked into the image. `etc/tmpfiles.d/virtiofs-secrets.conf` recreates the directories on boot.

## Fleet OS reference

Keep `VERSION` in sync with `fleets/vm-fleet.yaml` `spec.template.spec.os.image` (release tag after ImageBuild, not `org-base`).
