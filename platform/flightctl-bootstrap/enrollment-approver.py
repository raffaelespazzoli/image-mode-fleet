#!/usr/bin/env python3
"""Auto-approve Flight Control enrollment requests that come from std-vm VMs.

A pending EnrollmentRequest is approved only when its reported productUuid and
productSerial match the firmware UUID/serial of a running std-vm
VirtualMachineInstance. Labels come from that VMI (cluster truth), replacing the
agent-proposed ones. Anything that does not match stays pending for a human.

Calls the Flight Control API with the ServiceAccount token as a bearer token
(no `flightctl login`, so the login rate limit does not apply). Transient API
timeouts and 5xx responses are retried so a brief apiserver blip does not fail
the CronJob.
"""
import json
import os
import ssl
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

SA_DIR = "/var/run/secrets/kubernetes.io/serviceaccount"
K8S_API = "https://kubernetes.default.svc"
FLIGHTCTL_API = os.environ["FLIGHTCTL_API_URL"].rstrip("/") + "/api/v1"
VMI_SELECTOR = os.environ.get("VMI_SELECTOR", "app.kubernetes.io/name=std-vm")
LABEL_KEYS = ("fleet", "owner", "app")
CALL_TIMEOUT = int(os.environ.get("CALL_TIMEOUT", "20"))
CALL_ATTEMPTS = int(os.environ.get("CALL_ATTEMPTS", "4"))
RETRYABLE_HTTP = {408, 429, 500, 502, 503, 504}

with open(f"{SA_DIR}/token") as f:
    TOKEN = f.read().strip()

K8S_CTX = ssl.create_default_context(cafile=f"{SA_DIR}/ca.crt")
# The Flight Control route uses the cluster ingress cert, which ose-cli does not trust.
FCTL_CTX = ssl.create_default_context()
FCTL_CTX.check_hostname = False
FCTL_CTX.verify_mode = ssl.CERT_NONE


def _http_error_body(err):
    cached = getattr(err, "detail", None)
    if cached is not None:
        return cached
    try:
        err.detail = err.read().decode(errors="replace")
    except Exception:
        err.detail = ""
    return err.detail


def call(url, ctx, method="GET", body=None):
    data = json.dumps(body).encode() if body is not None else None
    delay = 1
    last_err = None
    for attempt in range(1, CALL_ATTEMPTS + 1):
        req = urllib.request.Request(url, data=data, method=method)
        req.add_header("Authorization", f"Bearer {TOKEN}")
        req.add_header("Accept", "application/json")
        if data is not None:
            req.add_header("Content-Type", "application/json")
        try:
            with urllib.request.urlopen(req, context=ctx, timeout=CALL_TIMEOUT) as resp:
                raw = resp.read()
                return json.loads(raw.decode()) if raw else {}
        except urllib.error.HTTPError as e:
            detail = _http_error_body(e)
            last_err = e
            if e.code not in RETRYABLE_HTTP or attempt == CALL_ATTEMPTS:
                raise
            print(
                f"retry {attempt}/{CALL_ATTEMPTS} HTTP {e.code} {method} {url}: {detail}",
                file=sys.stderr,
            )
        except (urllib.error.URLError, OSError) as e:
            last_err = e
            if attempt == CALL_ATTEMPTS:
                raise
            print(
                f"retry {attempt}/{CALL_ATTEMPTS} {method} {url}: {e}",
                file=sys.stderr,
            )
        time.sleep(delay)
        delay *= 2
    raise last_err


def std_vm_instances():
    q = urllib.parse.urlencode({"labelSelector": VMI_SELECTOR})
    vmis = call(f"{K8S_API}/apis/kubevirt.io/v1/virtualmachineinstances?{q}", K8S_CTX)
    by_uuid = {}
    for vmi in vmis.get("items", []):
        fw = vmi.get("spec", {}).get("domain", {}).get("firmware", {})
        labels = vmi["metadata"].get("labels", {})
        if not fw.get("uuid") or not all(labels.get(k) for k in LABEL_KEYS):
            continue
        by_uuid[fw["uuid"].lower()] = vmi
    return by_uuid


def is_pending(er):
    status = er.get("status") or {}
    if status.get("approval"):
        return False
    return not any(
        c.get("type") in ("Approved", "Denied") and c.get("status") == "True"
        for c in status.get("conditions") or []
    )


def main():
    try:
        vmis = std_vm_instances()
        ers = call(f"{FLIGHTCTL_API}/enrollmentrequests", FCTL_CTX).get("items", [])
    except urllib.error.HTTPError as e:
        print(
            f"ERROR listing VMIs or enrollment requests: HTTP {e.code} {_http_error_body(e)}",
            file=sys.stderr,
        )
        return 1
    except (urllib.error.URLError, OSError) as e:
        print(f"ERROR listing VMIs or enrollment requests: {e}", file=sys.stderr)
        return 1

    pending = [er for er in ers if is_pending(er)]
    print(f"{len(pending)} pending enrollment request(s), {len(vmis)} std-vm VMI(s)")

    failed = False
    for er in pending:
        name = er["metadata"]["name"]
        info = (er.get("spec", {}).get("deviceStatus") or {}).get("systemInfo") or {}
        uuid = (info.get("productUuid") or "").lower()
        vmi = vmis.get(uuid)
        if vmi is None:
            print(f"skip {name}: productUuid {uuid or '<none>'} matches no std-vm VMI")
            continue
        fw_serial = vmi["spec"]["domain"]["firmware"].get("serial", "")
        if fw_serial and info.get("productSerial", "").lower() != fw_serial.lower():
            print(f"skip {name}: productSerial does not match VMI {vmi['metadata']['namespace']}/{vmi['metadata']['name']}")
            continue

        vm_labels = vmi["metadata"]["labels"]
        labels = {"alias": vmi["metadata"]["name"], **{k: vm_labels[k] for k in LABEL_KEYS}}
        body = {"approved": True, "labels": labels, "replaceLabels": True}
        try:
            call(f"{FLIGHTCTL_API}/enrollmentrequests/{name}/approval", FCTL_CTX, "PUT", body)
        except urllib.error.HTTPError as e:
            failed = True
            print(
                f"ERROR approving {name}: HTTP {e.code} {_http_error_body(e)}",
                file=sys.stderr,
            )
            continue
        except (urllib.error.URLError, OSError) as e:
            failed = True
            print(f"ERROR approving {name}: {e}", file=sys.stderr)
            continue
        print(f"approved {name} as {vmi['metadata']['namespace']}/{vmi['metadata']['name']} {labels}")

    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
