#!/bin/bash
# Called by the Flight Control afterUpdating hook: reload systemd so Quadlet units
# are regenerated, then (re)start every owner Quadlet service.
set -euo pipefail
systemctl daemon-reload
shopt -s nullglob
for f in /etc/containers/systemd/*.container; do
  systemctl restart "$(basename "${f%.container}").service"
done
