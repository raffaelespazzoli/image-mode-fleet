#!/bin/bash
# Generate runtime-required derived TLS artifacts in place inside /run/secrets/spiffe:
#   - svid-bundle.p12       (1100:10003, 0640): PKCS12 truststore for Apicurio/JVM clients
#   - svid-1050.key.pem     (1050:1050,   0600): owner-UID key for workloads enforcing strict key ownership (e.g., PostgreSQL)
#
# All workloads read directly from /run/secrets/spiffe via group spiffe-consumers (10003,
# baked into the OS base image). Helper files are owned by infra (UID 1100).
# On SVID rotation, signals SIGHUP to rootless PostgreSQL
# for zero-downtime TLS reload. Quarkus and Redpanda auto-reload PEM files natively.
set -euo pipefail

export PATH=/usr/sbin:/usr/bin:/sbin:/bin

SPIFFE_UID=1100
SPIFFE_GID=10003
OWNER_UID=1050
OWNER_GID=1050
SPIFFE_DIR=/run/secrets/spiffe
PKCS12_PASS=changeit

acquire_lock() {
  mkdir -p /run/lock
  exec 9>/run/lock/imf-spiffe-derived.lock
  flock 9
}

ensure_owner_group() {
  if ! id -nG owner 2>/dev/null | grep -qw spiffe-consumers; then
    usermod -aG spiffe-consumers owner
    # Rootless systemd --user caches supplementary groups at start; restart so GroupAdd=keep-groups sees GID 10003.
    systemctl restart "user@${OWNER_UID}.service" 2>/dev/null || true
    # FetchIt bind-mounts /run/user/1050/podman/podman.sock as a single file; restart it to rebind the new socket inode.
    local fetchit_unit
    fetchit_unit=$(systemctl list-units "fetchit-*-fetchit.service" --no-legend --plain 2>/dev/null | awk '{print $1}' | head -n 1 || true)
    if [ -n "$fetchit_unit" ]; then
      systemctl restart "$fetchit_unit" 2>/dev/null || true
    fi
  fi
}

cert_matches_key() {
  local cert="$1" key="$2"
  local cpub kpub
  cpub=$(openssl x509 -in "$cert" -pubkey -noout 2>/dev/null) || return 1
  kpub=$(openssl pkey -in "$key" -pubout 2>/dev/null) || return 1
  [ -n "$cpub" ] && [ "$cpub" = "$kpub" ]
}

install_atomic() {
  local src="$1" dst="$2" uid="$3" gid="$4" mode="$5"
  local tmp
  tmp=$(mktemp "${SPIFFE_DIR}/.tmp.XXXXXX")
  cp "$src" "$tmp"
  chown "${uid}:${gid}" "$tmp"
  chmod "$mode" "$tmp"
  if command -v chcon >/dev/null 2>&1; then
    chcon -t container_file_t "$tmp" 2>/dev/null || true
  fi
  mv -f "$tmp" "$dst"
}

hash_file() {
  if [ -r "$1" ]; then
    sha256sum "$1" | awk '{print $1}'
  else
    echo ""
  fi
}

owner_podman() {
  runuser -u owner -- env XDG_RUNTIME_DIR="/run/user/${OWNER_UID}" podman "$@"
}

reload_workloads() {
  local svid_changed="$1"
  local bundle_changed="$2"

  if ! [ -S "/run/user/${OWNER_UID}/podman/podman.sock" ] && ! [ -d "/run/user/${OWNER_UID}" ]; then
    return 0
  fi

  if [ "$svid_changed" = "1" ] || [ "$bundle_changed" = "1" ]; then
    if owner_podman container exists postgres >/dev/null 2>&1 && \
       [ "$(owner_podman inspect -f '{{.State.Running}}' postgres 2>/dev/null || true)" = "true" ]; then
      echo "imf-spiffe-derived: signaling SIGHUP to rootless postgres"
      owner_podman kill --signal HUP postgres >/dev/null 2>&1 || true
    fi
  fi
}

cmd_sync() {
  ensure_owner_group

  local cert="${SPIFFE_DIR}/svid.crt.pem"
  local key="${SPIFFE_DIR}/svid.key.pem"
  local bundle="${SPIFFE_DIR}/bundle.crt.pem"

  if [ ! -s "$cert" ] || [ ! -s "$key" ] || [ ! -s "$bundle" ]; then
    echo "imf-spiffe-derived: waiting for spiffe-helper files in ${SPIFFE_DIR}"
    return 0
  fi

  # Guard against mid-rotation writes where cert and key are updated sequentially.
  local matched=0
  for _ in $(seq 1 5); do
    if cert_matches_key "$cert" "$key"; then
      matched=1
      break
    fi
    sleep 1
  done
  if [ "$matched" -ne 1 ]; then
    echo "imf-spiffe-derived: svid.crt.pem and svid.key.pem do not match yet; skipping this tick" >&2
    return 0
  fi

  local state_dir=/run/imf-spiffe-derived
  mkdir -p "$state_dir"
  local old_svid_h old_bundle_h new_svid_h new_bundle_h
  old_svid_h=$(cat "${state_dir}/svid.sha256" 2>/dev/null || true)
  old_bundle_h=$(cat "${state_dir}/bundle.sha256" 2>/dev/null || true)

  local had_previous=0
  if [ -n "$old_svid_h" ] && [ -n "$old_bundle_h" ]; then
    had_previous=1
  fi

  new_svid_h="$(hash_file "$cert"):$(hash_file "$key")"
  new_bundle_h="$(hash_file "$bundle")"

  local svid_changed=0
  local bundle_changed=0
  if [ "$old_svid_h" != "$new_svid_h" ] || \
     [ ! -s "${SPIFFE_DIR}/svid-1050.key.pem" ] || \
     [ "$(stat -c '%u:%g' "${SPIFFE_DIR}/svid-1050.key.pem" 2>/dev/null || true)" != "${OWNER_UID}:${OWNER_GID}" ]; then
    svid_changed=1
  fi
  if [ "$old_bundle_h" != "$new_bundle_h" ] || [ ! -s "${SPIFFE_DIR}/svid-bundle.p12" ]; then
    bundle_changed=1
  fi

  if [ "$svid_changed" -eq 0 ] && [ "$bundle_changed" -eq 0 ]; then
    return 0
  fi

  local stage
  stage=$(mktemp -d "${SPIFFE_DIR}/.stage.XXXXXX")
  trap 'rm -rf "${stage:-}"' RETURN

  if [ "$svid_changed" -eq 1 ]; then
    install_atomic "$key" "${SPIFFE_DIR}/svid-1050.key.pem" "$OWNER_UID" "$OWNER_GID" 0600
    printf '%s\n' "$new_svid_h" > "${state_dir}/svid.sha256"
  fi

  if [ "$bundle_changed" -eq 1 ]; then
    openssl pkcs12 -export -nokeys \
      -jdktrust anyExtendedKeyUsage \
      -in "$bundle" \
      -out "${stage}/svid-bundle.p12" \
      -passout "pass:${PKCS12_PASS}"
    install_atomic "${stage}/svid-bundle.p12" "${SPIFFE_DIR}/svid-bundle.p12" "$SPIFFE_UID" "$SPIFFE_GID" 0640
    printf '%s\n' "$new_bundle_h" > "${state_dir}/bundle.sha256"
  fi

  echo "imf-spiffe-derived: updated ${SPIFFE_DIR} (svid_changed=${svid_changed} bundle_changed=${bundle_changed})"

  if [ "$had_previous" -eq 1 ]; then
    reload_workloads "$svid_changed" "$bundle_changed"
  fi
}

cmd_hook() {
  chmod 0755 "$0"
  ensure_owner_group
  restorecon "$0" \
    /etc/systemd/system/imf-spiffe-derived.service \
    /etc/systemd/system/imf-spiffe-derived.path 2>/dev/null || true
  systemctl daemon-reload
  systemctl enable imf-spiffe-derived.service
  systemctl restart imf-spiffe-derived.service
  systemctl enable --now imf-spiffe-derived.path
}

ACTION="${1:-sync}"
case "$ACTION" in
  sync)
    acquire_lock
    cmd_sync
    ;;
  hook)
    cmd_hook
    ;;
  *)
    echo "usage: $0 {sync|hook}" >&2
    exit 2
    ;;
esac
