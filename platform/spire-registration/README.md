# SPIRE registration for std-vm

CronJob `spire-registration` (every 5 minutes) lists Secrets labeled
`image-mode-fleet.io/spire-bootstrap=true` (written by the std-vm Spire
`Certificate`) and ensures each has a SPIRE workload entry:

- `parentID`: `spiffe://etl7.ocp.rht-labs.com/spire/agent/x509pop/<sha1-fingerprint>`
- `spiffeID`: `spiffe://etl7.ocp.rht-labs.com/fedora-bootc-fleet/workload`
- selector: `unix:uid:10002` (spiffe-helper)

Requires `pods/exec` on `spire-server-0` in `zero-trust-workload-identity-manager`.

```bash
oc -n edge-manager create job --from=cronjob/spire-registration register-now
oc -n edge-manager logs job/register-now
```
