#!/usr/bin/env bash
# Every owners/<team>/<app> must have a matching vms/<team>/<app> and a FetchIt
# Quadlet bundle under quadlet/ with at least one .container unit.
set -euo pipefail
cd "$(dirname "$0")/.."
rc=0
for d in owners/*/*/; do
  d=${d%/}; team=$(basename "$(dirname "$d")"); app=$(basename "$d")
  [ -d "vms/$team/$app" ] || { echo "missing vms/$team/$app"; rc=1; }
  bundle="$d/quadlet"
  [ -d "$bundle" ] || { echo "missing $bundle"; rc=1; continue; }
  ls "$bundle"/*.container >/dev/null 2>&1 || { echo "$bundle has no .container file"; rc=1; }
done
exit $rc
