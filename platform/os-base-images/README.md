# OS base images

Per-distro bootc cattle images. Each subdirectory is one base (today: `fedora/`).

Deployed by Argo as Application `platform-os-base-images` (ApplicationSet `platform`).
Per distro:

- Shipwright `Build` (in `edge-manager`) builds and pushes the bootc image.
- `golden-image.yaml` (in `openshift-virtualization-os-images`): CDI `DataSource` that `std-vm`
  VMs clone their root disk from, plus a CronJob that tracks the image digest, populates a new
  PVC with the bootc-volume-populator on every rebuild, and repoints the `DataSource`.
