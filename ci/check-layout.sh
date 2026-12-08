#!/usr/bin/env bash
# Every owners/<team>/<app> must have a matching vms/<team>/<app>, a Quadlet unit,
# and its Quadlets must not shadow organization units.
set -euo pipefail
cd "$(dirname "$0")/.."
rc=0
for d in owners/*/*/; do
  d=${d%/}; team=$(basename "$(dirname "$d")"); app=$(basename "$d")
  [ -d "vms/$team/$app" ] || { echo "missing vms/$team/$app"; rc=1; }
  ls "$d"/*.container >/dev/null 2>&1 || { echo "$d has no .container file"; rc=1; }
  for f in "$d"/*.container; do
    b=$(basename "$f")
    [ -e "platform/os-base-images/fedora/usr/share/containers/systemd/$b" ] && { echo "$d/$b shadows an organization unit"; rc=1; }
  done
done
exit $rc
