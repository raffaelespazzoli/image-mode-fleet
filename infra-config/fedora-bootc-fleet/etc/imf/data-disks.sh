#!/bin/bash
# Infra-managed format, mount, and unmount for IMF secondary data disks.
# Runs at boot (imf-data-disks.service) and on udev hot-plug/unplug events
# (virtio-blk and KubeVirt virtio-scsi disks with serials).
#
# Optional per-VM overrides (written by std-vm cloud-init):
#   /etc/imf/data-disks.conf -> serial|filesystem|label|mountPath
# Disks not listed there default to xfs, label IMF_<SERIAL>, /var/mnt/<serial>.
set -euo pipefail

export PATH=/usr/sbin:/usr/bin:/sbin:/bin

OWNER_UID=1050
OWNER_GID=1050
CONF=/etc/imf/data-disks.conf

acquire_lock() {
  mkdir -p /run/lock
  exec 9>/run/lock/imf-data-disks.lock
  flock 9
}

normalize_serial() {
  local raw="$1"
  echo "${raw#0QEMU_QEMU_HARDDISK_}"
}

resolve_spec() {
  local serial="$1"
  local line=""
  if [ -r "$CONF" ]; then
    line=$(awk -F'|' -v s="$serial" '$0 !~ /^[[:space:]]*(#|$)/ && $1 == s {print; exit}' "$CONF")
  fi
  if [ -n "$line" ]; then
    IFS='|' read -r _ SPEC_FS SPEC_LABEL SPEC_MOUNT <<<"$line"
  else
    SPEC_FS="xfs"
    local clean
    clean=$(printf '%s' "$serial" | tr '[:lower:]' '[:upper:]' | tr -cd 'A-Z0-9' | cut -c1-8)
    SPEC_LABEL="IMF_${clean}"
    SPEC_MOUNT="/var/mnt/${serial}"
  fi
  SPEC_FS="${SPEC_FS:-xfs}"
  SPEC_MOUNT="${SPEC_MOUNT:-/var/mnt/${serial}}"
  if [ -z "${SPEC_LABEL:-}" ]; then
    local clean
    clean=$(printf '%s' "$serial" | tr '[:lower:]' '[:upper:]' | tr -cd 'A-Z0-9' | cut -c1-8)
    SPEC_LABEL="IMF_${clean}"
  fi
}

is_os_disk() {
  local dev="$1"
  lsblk -no MOUNTPOINTS "$dev" 2>/dev/null | grep -Eq '^(/|/boot|/boot/efi|/sysroot|/etc)$'
}

mount_one() {
  local serial="$1"
  local dev="$2"

  if [ ! -b "$dev" ]; then
    echo "imf-data-disks: $dev is not a block device, skipping" >&2
    return 0
  fi
  if is_os_disk "$dev"; then
    echo "imf-data-disks: $dev backs an OS mountpoint, refusing to touch" >&2
    return 0
  fi

  resolve_spec "$serial"
  echo "imf-data-disks: serial=${serial} dev=${dev} fs=${SPEC_FS} label=${SPEC_LABEL} mount=${SPEC_MOUNT}"

  if ! blkid "$dev" >/dev/null 2>&1; then
    "mkfs.${SPEC_FS}" -L "$SPEC_LABEL" "$dev"
  fi

  mkdir -p "$SPEC_MOUNT"
  if ! mountpoint -q "$SPEC_MOUNT"; then
    mount "$dev" "$SPEC_MOUNT"
  fi
  chown "${OWNER_UID}:${OWNER_GID}" "$SPEC_MOUNT"
}

find_dev_for_serial() {
  local serial="$1"
  local cand
  for cand in \
    "/dev/disk/by-id/virtio-${serial}" \
    "/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_${serial}"; do
    if [ -e "$cand" ]; then
      readlink -f "$cand"
      return 0
    fi
  done
  return 1
}

cmd_add() {
  local serial
  serial=$(normalize_serial "$1")
  local dev=""
  for _ in $(seq 1 15); do
    if dev=$(find_dev_for_serial "$serial"); then
      break
    fi
    sleep 1
  done
  if [ -z "$dev" ]; then
    echo "imf-data-disks: device for serial=${serial} not found" >&2
    return 1
  fi
  mount_one "$serial" "$dev"
}

cmd_remove() {
  local serial
  serial=$(normalize_serial "$1")
  resolve_spec "$serial"
  if mountpoint -q "$SPEC_MOUNT"; then
    echo "imf-data-disks: unmounting removed disk serial=${serial} from ${SPEC_MOUNT}"
    umount -l "$SPEC_MOUNT"
  fi
}

cmd_reconcile() {
  # Unmount any stale /var/mnt/* entries whose backing block device is gone.
  while read -r src target _; do
    case "$target" in
      /var/mnt/*)
        if [ ! -b "$src" ]; then
          echo "imf-data-disks: unmounting stale ${target} (${src} gone)"
          umount -l "$target" || true
        fi
        ;;
    esac
  done < /proc/mounts

  # Format and mount all attached virtio-blk and QEMU virtio-scsi data disks.
  local link base serial dev
  shopt -s nullglob
  for link in /dev/disk/by-id/virtio-* /dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_*; do
    base=$(basename "$link")
    case "$base" in
      *-part*) continue ;;
      virtio-*) serial="${base#virtio-}" ;;
      scsi-0QEMU_QEMU_HARDDISK_*) serial="${base#scsi-0QEMU_QEMU_HARDDISK_}" ;;
      *) continue ;;
    esac
    dev=$(readlink -f "$link")
    mount_one "$serial" "$dev"
  done
  shopt -u nullglob
}

cmd_hook() {
  chmod 0755 "$0"
  restorecon "$0" /etc/systemd/system/imf-data-disks*.service /etc/udev/rules.d/90-imf-data-disks.rules 2>/dev/null || true
  systemctl daemon-reload
  udevadm control --reload-rules
  systemctl enable imf-data-disks.service
  systemctl restart imf-data-disks.service
}

ACTION="${1:-reconcile}"
case "$ACTION" in
  reconcile)
    acquire_lock
    cmd_reconcile
    ;;
  add)
    acquire_lock
    cmd_add "${2:?serial required}"
    ;;
  remove)
    acquire_lock
    cmd_remove "${2:?serial required}"
    ;;
  hook)
    cmd_hook
    ;;
  *)
    echo "usage: $0 {reconcile|add <serial>|remove <serial>|hook}" >&2
    exit 2
    ;;
esac
