# Deferred work

- source_plan: `_bmad-output/initiative-gitops-image-mode-vm-fleets/plan-os-image-spire-flightctl-imagebuild.md`
  summary: Wire VM templates to mount virtiofs TLS Secrets at `/var/run/secret/{flightctl,spire}` and stop cloud-init from overwriting `/etc/flightctl/config.yaml`.
  evidence: Enrollment secrets still use `write_files` to `/etc/flightctl/config.yaml`; that would replace the image-baked virtiofs path config. Day-1 virtiofs VM wiring was outside this change’s tasks.

- source_plan: `_bmad-output/initiative-gitops-image-mode-vm-fleets/plan-os-image-spire-flightctl-imagebuild.md`
  summary: Ensure enrollment `default-labels` (fleet/owner/app) are set once virtiofs replaces cloud-init enrollment embeds.
  evidence: Baked FlightCTL stub has no `default-labels`; labels today still depend on enrollment-secret cloud-init until Day-1 virtiofs lands.
