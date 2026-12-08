# ImageBuild / ImageExport (unused)

Flight Control `ImageBuild` / `ImageExport` are **not** part of the current pipeline.

The OS image installs `flightctl-agent` in `platform/os-base-images/fedora/Containerfile` and is built with podman or Shipwright (`platform/os-base-images/fedora/shipwright-build.yaml`).

Keep this directory only as a historical note; do not wire these objects into the bootstrap Job unless you deliberately re-adopt ImageBuild.
