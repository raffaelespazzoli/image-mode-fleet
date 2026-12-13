#!/usr/bin/env bash
# Validate owner OTel fragments (no sink definitions) and exec otelcol-contrib
# with infra then owner --config files in lexical order.
set -euo pipefail

INFRA_DIR="${OTELCOL_INFRA_DIR:-/etc/otelcol/config.d/00-infra}"
OWNER_DIR="${OTELCOL_OWNER_DIR:-/etc/otelcol/config.d/50-owner}"
OTELCOL_BIN="${OTELCOL_BIN:-/otelcol-contrib}"

# Allowed pipeline exporter names (infra-defined nop sinks).
ALLOWED_PIPELINE_EXPORTERS='nop/metrics|nop/logs'

die() {
  echo "otelcol-start: $*" >&2
  exit 1
}

# Strip YAML comments and blank lines for simple checks.
strip_comments() {
  sed -E 's/[[:space:]]+#.*$//;/^[[:space:]]*$/d' "$1"
}

# Top-level keys only (column 0). Owners may not define exporters or connectors.
forbid_top_level_sinks() {
  local f="$1"
  local hit
  hit="$(strip_comments "$f" | grep -E '^(exporters|connectors):' || true)"
  if [[ -n "$hit" ]]; then
    die "owner file forbids top-level exporters/connectors: $f"$'\n'"$hit"
  fi
}

# Pipeline exporters: must only reference nop/metrics and/or nop/logs.
# Handles inline lists and simple multi-line "- name" lists under exporters:.
check_pipeline_exporters() {
  local f="$1"
  local line rest item in_exporters=0
  while IFS= read -r line || [[ -n "$line" ]]; do
    # Drop comments
    line="${line%%#*}"
    [[ -z "${line//[[:space:]]/}" ]] && continue

    if [[ "$line" =~ ^[[:space:]]+exporters:[[:space:]]*(.*)$ ]]; then
      rest="${BASH_REMATCH[1]}"
      if [[ -z "${rest//[[:space:]]/}" ]]; then
        in_exporters=1
        continue
      fi
      in_exporters=0
      # Inline: [nop/metrics, nop/logs] or nop/metrics
      rest="${rest#"${rest%%[![:space:]]*}"}"
      rest="${rest%"${rest##*[![:space:]]}"}"
      rest="${rest#[}"
      rest="${rest%]}"
      IFS=',' read -ra items <<< "$rest"
      for item in "${items[@]}"; do
        item="${item#"${item%%[![:space:]]*}"}"
        item="${item%"${item##*[![:space:]]}"}"
        [[ -z "$item" ]] && continue
        if [[ ! "$item" =~ ^(nop/metrics|nop/logs)$ ]]; then
          die "owner pipeline exporter not allowed ($item) in $f; use nop/metrics or nop/logs"
        fi
      done
      continue
    fi

    if (( in_exporters )); then
      # End of exporters list: next key at same/less indent that is not a list item
      if [[ "$line" =~ ^[[:space:]]+-[[:space:]]+(.+)$ ]]; then
        item="${BASH_REMATCH[1]}"
        item="${item#"${item%%[![:space:]]*}"}"
        item="${item%"${item##*[![:space:]]}"}"
        if [[ ! "$item" =~ ^(nop/metrics|nop/logs)$ ]]; then
          die "owner pipeline exporter not allowed ($item) in $f; use nop/metrics or nop/logs"
        fi
        continue
      fi
      # Non-list line ends the exporters block
      in_exporters=0
    fi
  done < "$f"
}

# Owner YAML may only introduce receivers, processors, and service (pipelines).
forbid_disallowed_top_keys() {
  local f="$1"
  local key
  while IFS= read -r key; do
    case "$key" in
      receivers:|processors:|service:) ;;
      *)
        die "owner file may only define receivers, processors, service — found $key in $f"
        ;;
    esac
  done < <(strip_comments "$f" | grep -E '^[A-Za-z0-9_/-]+:' || true)
}

validate_owner_file() {
  local f="$1"
  [[ -f "$f" ]] || return 0
  case "$f" in
    *.yaml|*.yml) ;;
    *) return 0 ;;
  esac
  forbid_top_level_sinks "$f"
  forbid_disallowed_top_keys "$f"
  check_pipeline_exporters "$f"
}

collect_configs() {
  local dir="$1"
  local -a files=()
  [[ -d "$dir" ]] || return 0
  # shellcheck disable=SC2012
  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    files+=("$f")
  done < <(find "$dir" -maxdepth 1 -type f \( -name '*.yaml' -o -name '*.yml' \) | sort)
  printf '%s\n' "${files[@]}"
}

main() {
  [[ -x "$OTELCOL_BIN" || -f "$OTELCOL_BIN" ]] || die "collector binary not found: $OTELCOL_BIN"

  local f
  if [[ -d "$OWNER_DIR" ]]; then
    while IFS= read -r f; do
      [[ -n "$f" ]] || continue
      validate_owner_file "$f"
    done < <(collect_configs "$OWNER_DIR")
  fi

  local -a args=()
  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    args+=("--config=file:${f}")
  done < <(collect_configs "$INFRA_DIR")

  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    args+=("--config=file:${f}")
  done < <(collect_configs "$OWNER_DIR")

  (( ${#args[@]} > 0 )) || die "no config files under $INFRA_DIR or $OWNER_DIR"

  echo "otelcol-start: starting with ${#args[@]} config file(s)" >&2
  exec "$OTELCOL_BIN" "${args[@]}"
}

main "$@"
