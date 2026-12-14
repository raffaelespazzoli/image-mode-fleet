#!/usr/bin/bash
# Install baked SELinux modules once (virtiofs ConditionPathExists for TLS mounts).
set -euo pipefail

PP=/usr/share/selinux/packages/org_virtiofs_secrets.pp
if [[ -f "$PP" ]] && command -v semodule >/dev/null \
  && ! semodule -l 2>/dev/null | grep -q '^org_virtiofs_secrets'; then
  semodule -i "$PP" || true
fi
