# Fedora OS base image

Fedora 46 bootc with `flightctl-agent`, guest tools, and virtiofs-oriented FlightCTL
config (`/var/run/secret/flightctl/{tls.crt,tls.key,ca.crt}`). Certs are not baked in.

## Local build

```bash
VERSION="$(tr -d '\n' < VERSION)"
IMG="quay.io/raffaelespazzoli/image-mode-fleet:${VERSION}"
podman build -t "${IMG}" -f Containerfile .
podman push "${IMG}"
```

## OpenShift (Shipwright)

The `Build` CR `os-base-fedora` is applied via `platform/` kustomize. It pushes with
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

Keep `fleets/vm-fleet.yaml` `os.image` on the same tag as `VERSION` / Build output.

## Container disk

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
| `/var/run/secret/flightctl` | `tls.crt`, `tls.key`, `ca.crt` | FlightCTL enrollment |
| `/var/run/secret/spire` | (reserved) | SPIRE x509pop later |
