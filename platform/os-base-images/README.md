# OS base images

Per-distro bootc cattle images. Each subdirectory is one base (today: `fedora/`).

Deployed by Argo as Application `platform-os-base-images` (ApplicationSet `platform`).
Per distro:

- Shipwright `Build` (in `edge-manager`) builds and pushes the bootc image.
- `golden-image.yaml` (in `openshift-virtualization-os-images`): `BootcImage` + PVC
  populated by the bootc-volume-populator, exposed as a CDI `DataSource` that `std-vm`
  VMs clone their root disk from.
