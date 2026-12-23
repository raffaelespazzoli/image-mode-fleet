# Flight Control bootstrap

Applies non-CRD Flight Control objects (`Repository`, `ResourceSync`) via an Argo CD PostSync Job.

## OCI registry credentials

1. Create a dockerconfigjson Secret in `edge-manager` (not committed):

```bash
oc create secret docker-registry registry-credentials \
  -n edge-manager \
  --docker-server=quay.io \
  --docker-username='raffaelespazzoli' \
  --docker-password='YOUR_QUAY_TOKEN' \
  --docker-email='unused@example.com'
```

Or from an existing podman/docker login:

```bash
oc create secret generic registry-credentials \
  -n edge-manager \
  --type=kubernetes.io/dockerconfigjson \
  --from-file=.dockerconfigjson=$HOME/.docker/config.json
```

2. The Job mounts that Secret, downloads `flightctl` from the CLI artifacts Route (`curl -k` + tar), injects `ociAuth` via `inject-oci-auth.py`, logs in as `flightctl-admin`, then `flightctl apply`s the bootstrap objects.

`rbac.yaml` binds Group `cluster-admin` (raffa) and SA `flightctl-admin` to `view` + `flightctl-admin-edge-manager` in this namespace.

## Enrollment auto-approval

RHEM 1.3.2 has no enrollment approval policy API, so CronJob `flightctl-enrollment-approver`
(every minute, `enrollment-approver.py`) does it. A pending `EnrollmentRequest` is approved only
when its `systemInfo.productUuid` / `productSerial` match the firmware UUID / serial of a running
`std-vm` VirtualMachineInstance. The device gets labels from that VMI (`alias=<vm>`, `fleet`,
`owner`, `app`; agent-proposed labels are replaced). Non-matching requests stay pending for manual
approval.

It calls the Flight Control API with its ServiceAccount token as a bearer token (no
`flightctl login`, so the 20/h login rate limit does not apply). RBAC: cluster-wide
`get/list` on VMIs, plus `view` and `flightctl-installer-edge-manager` (enrollment request
`get/list` + approval `update`) in `edge-manager`. Transient Kubernetes or Flight
Control timeouts and 5xx responses are retried with backoff; the Job also retries
failed pods (`backoffLimit: 2`).

The firmware UUID is visible to anyone who can read the VMI, so this check is only as strong as
access to an enrollment certificate (minted per VM by the std-vm enrollment Job).

```bash
oc -n edge-manager get jobs | rg enrollment-approver
oc -n edge-manager logs job/<latest flightctl-enrollment-approver-NNNNN job>
```

## Manual Job run (without Argo)

```bash
oc apply -k platform/flightctl-bootstrap/
oc -n edge-manager delete job flightctl-bootstrap --ignore-not-found
oc apply -k platform/flightctl-bootstrap/
oc -n edge-manager logs -f job/flightctl-bootstrap
```
