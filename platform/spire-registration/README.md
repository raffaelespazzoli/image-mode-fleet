# SPIRE registration for std-vm

CronJob `spire-registration` (every 5 minutes) lists Secrets labeled
`image-mode-fleet.io/spire-bootstrap=true` (written by the std-vm Spire
`Certificate`) and ensures each has a SPIRE workload entry:

- `parentID`: `spiffe://etl7.ocp.rht-labs.com/spire/agent/x509pop/<sha1-fingerprint>`
- `spiffeID`: `spiffe://etl7.ocp.rht-labs.com/vms/<owner>/<app>/<name>`
  (from Secret labels `owner`, `app`, `app.kubernetes.io/instance`)
- `dns`: `<app>.<owner>.svc.cluster.local` (X.509 SVID DNS SAN for inter-VM TLS hostname verification; existing entries missing the DNS SAN are updated in place)
- selector: `unix:uid:1100` (rootless SPIFFE Helper as the `infra` user)
- transitional second entry: `unix:uid:10002` while `SPIFFE_HELPER_UID_LEGACY` is set

Example: `spiffe://etl7.ocp.rht-labs.com/vms/team-payments/payments-api/payments-api-01`

Requires `pods/exec` on `spire-server-0` in `zero-trust-workload-identity-manager`.
Transient Kubernetes API timeouts during `wait`/`get`/`exec` are retried with backoff;
the Job also retries failed pods (`backoffLimit: 2`).

```bash
oc -n edge-manager create job --from=cronjob/spire-registration register-now
oc -n edge-manager logs job/register-now
```

After changing the spiffeID scheme, delete stale SPIRE entries that still use
`…/fedora-bootc-fleet/workload` (or wait for agents to pick up new JWTs once the
new entries exist and helpers renew).
