# payments-worker

Owner workloads for this VM live under `quadlet/`. FetchIt (rootless) deploys every
`*.container` / supporting file in that directory on a schedule. Add another app by
adding another unit file in `quadlet/` — no Fleet or FetchIt config change.

Infra (Spire/Vault/FetchIt engine) is managed by FlightCTL Fleet `fedora-bootc-fleet`.
