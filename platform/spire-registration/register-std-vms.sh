#!/bin/bash
# Idempotently create or update SPIRE workload entries for every std-vm bootstrap Secret.
# parentID is derived from the leaf cert SHA1 fingerprint (x509pop).
# spiffeID is derived from Secret labels: spiffe://<td>/vms/<owner>/<app>/<name>
# DNS SAN is derived from Secret labels: <app>.<owner>.svc.cluster.local
#
# Rootless SPIFFE Helper runs as the infra user, so the unix selector is that UID.
# SPIFFE_HELPER_UID_LEGACY (optional) keeps a second entry for the previous helper
# UID until every guest has switched.
set -euo pipefail

ZTWIM_NS="${ZTWIM_NS:?}"
TRUST_DOMAIN="${TRUST_DOMAIN:?}"
SPIFFE_HELPER_UID="${SPIFFE_HELPER_UID:?}"
JWT_SVID_TTL="${JWT_SVID_TTL:?}"
SECRET_LABEL="${SECRET_LABEL:?}"
SPIFFE_HELPER_UID_LEGACY="${SPIFFE_HELPER_UID_LEGACY:-}"
# Optional override for a single shared ID (tests only). Empty = per-VM from labels.
WORKLOAD_SPIFFE_ID="${WORKLOAD_SPIFFE_ID:-}"

fingerprint_of_pem() {
  local pem="$1"
  if command -v openssl >/dev/null 2>&1; then
    printf '%s\n' "$pem" | openssl x509 -fingerprint -sha1 -noout | tr -d ':' | awk -F= '{print tolower($2)}'
  else
    printf '%s\n' "$pem" | awk '/BEGIN CERTIFICATE/{f=1;next}/END CERTIFICATE/{f=0;exit}f' | base64 -d | sha1sum | awk '{print $1}'
  fi
}

workload_spiffe_id_for_secret() {
  local ns="$1" name="$2"
  if [[ -n "${WORKLOAD_SPIFFE_ID}" ]]; then
    printf '%s\n' "${WORKLOAD_SPIFFE_ID}"
    return
  fi
  local owner app instance
  owner=$(oc get secret "$name" -n "$ns" -o jsonpath='{.metadata.labels.owner}')
  app=$(oc get secret "$name" -n "$ns" -o jsonpath='{.metadata.labels.app}')
  instance=$(oc get secret "$name" -n "$ns" -o jsonpath='{.metadata.labels.app\.kubernetes\.io/instance}')
  if [[ -z "${owner}" || -z "${app}" || -z "${instance}" ]]; then
    echo "ERROR: ${ns}/${name} missing labels owner/app/app.kubernetes.io/instance (got owner=${owner:-} app=${app:-} instance=${instance:-})" >&2
    return 1
  fi
  printf 'spiffe://%s/vms/%s/%s/%s\n' "${TRUST_DOMAIN}" "${owner}" "${app}" "${instance}"
}

# Print the Entry ID of the parent/spiffeID entry that already carries selector.
entry_id_for_selector() {
  local show="$1" selector="$2"
  printf '%s\n' "$show" | awk -v sel="$selector" '
    /^Entry ID/ { id=$NF }
    $0 ~ "Selector[[:space:]]*:[[:space:]]*" sel "$" { print id; exit }
  '
}

entry_has_dns() {
  local show="$1" dns="$2" entry_id="$3"
  printf '%s\n' "$show" | awk -v want="$dns" -v eid="$entry_id" '
    /^Entry ID/ { id=$NF; in_entry=(id==eid) }
    in_entry && $0 ~ "DNS name" && $0 ~ want { found=1 }
    END { exit found ? 0 : 1 }
  '
}

ensure_entry() {
  local parent_id="$1" spiffe_id="$2" selector="$3" dns_name="$4"
  shift 4
  local dns_args=("$@")
  local show entry_id

  show=$(oc exec -n "${ZTWIM_NS}" "${SPIRE_POD}" -c spire-server -- \
    "${SPIRE_BIN}" entry show \
    -parentID "${parent_id}" \
    -spiffeID "${spiffe_id}" 2>&1 || true)

  entry_id=$(entry_id_for_selector "$show" "$selector" || true)
  if [[ -n "${entry_id}" ]]; then
    if [[ -n "${dns_name}" ]] && ! entry_has_dns "$show" "$dns_name" "$entry_id"; then
      if oc exec -n "${ZTWIM_NS}" "${SPIRE_POD}" -c spire-server -- \
        "${SPIRE_BIN}" entry update \
        -entryID "${entry_id}" \
        -parentID "${parent_id}" \
        -spiffeID "${spiffe_id}" \
        -selector "${selector}" \
        -jwtSVIDTTL "${JWT_SVID_TTL}" \
        "${dns_args[@]}"; then
        echo "updated ${selector} (added dns=${dns_name})"
      else
        echo "ERROR: entry update failed for ${selector}" >&2
        return 1
      fi
    else
      echo "entry exists for ${selector} — skip"
    fi
    return 0
  fi

  # Existing entry with a stale selector (for example unix:uid:10002) and no
  # matching selector yet: update that entry in place when it is the only one.
  if echo "${show}" | grep -Eq "Found 1 entr" && [[ "${selector}" == "unix:uid:${SPIFFE_HELPER_UID}" ]]; then
    entry_id=$(echo "${show}" | awk '/^Entry ID/{print $NF; exit}')
    if [[ -z "${entry_id}" ]]; then
      echo "ERROR: could not parse Entry ID for ${spiffe_id}" >&2
      return 1
    fi
    if oc exec -n "${ZTWIM_NS}" "${SPIRE_POD}" -c spire-server -- \
      "${SPIRE_BIN}" entry update \
      -entryID "${entry_id}" \
      -parentID "${parent_id}" \
      -spiffeID "${spiffe_id}" \
      -selector "${selector}" \
      -jwtSVIDTTL "${JWT_SVID_TTL}" \
      "${dns_args[@]}"; then
      echo "updated selector to ${selector}"
      return 0
    fi
    echo "ERROR: entry selector update failed" >&2
    return 1
  fi

  if oc exec -n "${ZTWIM_NS}" "${SPIRE_POD}" -c spire-server -- \
    "${SPIRE_BIN}" entry create \
    -parentID "${parent_id}" \
    -spiffeID "${spiffe_id}" \
    -selector "${selector}" \
    -jwtSVIDTTL "${JWT_SVID_TTL}" \
    "${dns_args[@]}"; then
    echo "created ${selector}"
  else
    echo "ERROR: entry create failed for ${selector}" >&2
    return 1
  fi
}

echo "=== SPIRE registration for std-vm Secrets (${SECRET_LABEL}) ==="

SPIRE_POD="spire-server-0"
oc wait --for=condition=Ready "pod/${SPIRE_POD}" -n "${ZTWIM_NS}" --timeout=120s
SPIRE_BIN=$(oc exec -n "${ZTWIM_NS}" "${SPIRE_POD}" -c spire-server -- \
  sh -c 'command -v spire-server 2>/dev/null || find / -name spire-server -type f 2>/dev/null | head -1')
if [[ -z "${SPIRE_BIN}" ]]; then
  echo "ERROR: spire-server binary not found" >&2
  exit 1
fi

mapfile -t SECRETS < <(oc get secrets -A -l "${SECRET_LABEL}" -o jsonpath='{range .items[*]}{.metadata.namespace}{"/"}{.metadata.name}{"\n"}{end}')
if [[ ${#SECRETS[@]} -eq 0 || -z "${SECRETS[0]:-}" ]]; then
  echo "No Secrets with label ${SECRET_LABEL}; nothing to do."
  exit 0
fi

failed=0
for ref in "${SECRETS[@]}"; do
  ns="${ref%%/*}"
  name="${ref#*/}"
  echo "--- ${ns}/${name}"
  CERT_PEM=$(oc get secret "$name" -n "$ns" -o jsonpath='{.data.tls\.crt}' | base64 -d || true)
  if [[ -z "${CERT_PEM}" ]]; then
    echo "skip: missing tls.crt"
    continue
  fi
  FINGERPRINT=$(fingerprint_of_pem "${CERT_PEM}")
  if [[ -z "${FINGERPRINT}" ]]; then
    echo "ERROR: fingerprint failed for ${ns}/${name}" >&2
    failed=1
    continue
  fi
  PARENT_ID="spiffe://${TRUST_DOMAIN}/spire/agent/x509pop/${FINGERPRINT}"
  if ! SPIFFE_ID=$(workload_spiffe_id_for_secret "$ns" "$name"); then
    failed=1
    continue
  fi
  OWNER_LABEL=$(oc get secret "$name" -n "$ns" -o jsonpath='{.metadata.labels.owner}')
  APP_LABEL=$(oc get secret "$name" -n "$ns" -o jsonpath='{.metadata.labels.app}')
  DNS_NAME=""
  DNS_ARGS=()
  if [[ -n "${OWNER_LABEL}" && -n "${APP_LABEL}" ]]; then
    DNS_NAME="${APP_LABEL}.${OWNER_LABEL}.svc.cluster.local"
    DNS_ARGS=(-dns "${DNS_NAME}")
  fi
  echo "parentID=${PARENT_ID}"
  echo "spiffeID=${SPIFFE_ID}"
  if [[ -n "${DNS_NAME}" ]]; then
    echo "dns=${DNS_NAME}"
  fi

  if ! ensure_entry "${PARENT_ID}" "${SPIFFE_ID}" "unix:uid:${SPIFFE_HELPER_UID}" "${DNS_NAME}" "${DNS_ARGS[@]}"; then
    failed=1
    continue
  fi
  if [[ -n "${SPIFFE_HELPER_UID_LEGACY}" && "${SPIFFE_HELPER_UID_LEGACY}" != "${SPIFFE_HELPER_UID}" ]]; then
    if ! ensure_entry "${PARENT_ID}" "${SPIFFE_ID}" "unix:uid:${SPIFFE_HELPER_UID_LEGACY}" "${DNS_NAME}" "${DNS_ARGS[@]}"; then
      failed=1
    fi
  fi
done

echo "=== done (failed=${failed}) ==="
exit "${failed}"
