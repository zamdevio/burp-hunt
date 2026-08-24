#!/usr/bin/env bash
# Canonical repo root discovery — works for any clone path, user, or directory name.
# Source from repo scripts; do not hardcode absolute paths to this repository.
set -euo pipefail

# Marker files that identify the repo root (all must exist).
_BURP_REPO_MARKERS=(requirements.txt core/mcp.sh core/bridge.py)

_burp_has_repo_markers() {
  local dir=$1 m
  for m in "${_BURP_REPO_MARKERS[@]}"; do
    [[ -f "$dir/$m" ]] || return 1
  done
  return 0
}

# Walk upward from a starting directory until repo markers match.
_burp_find_root_from() {
  local dir=$1
  dir="$(cd "$dir" && pwd)"
  while [[ "$dir" != "/" ]]; do
    if _burp_has_repo_markers "$dir"; then
      printf '%s' "$dir"
      return 0
    fi
    dir="$(dirname "$dir")"
  done
  return 1
}

# Print absolute repo root (no trailing slash).
burp_repo_root() {
  if [[ -n "${BURP_REPO_ROOT:-}" ]]; then
    printf '%s' "$BURP_REPO_ROOT"
    return 0
  fi
  local anchor start
  # Caller can set BURP_REPO_ANCHOR to a file path before sourcing.
  anchor="${BURP_REPO_ANCHOR:-${BASH_SOURCE[1]:-${BASH_SOURCE[0]}}}"
  start="$(cd "$(dirname "$anchor")" && pwd)"
  _burp_find_root_from "$start"
}

# Set and export BURP_REPO_ROOT; print root path.
burp_export_repo_root() {
  local root
  root="$(burp_repo_root)" || {
    echo "burp_repo_root: could not find repo root (missing markers?)" >&2
    return 1
  }
  export BURP_REPO_ROOT="$root"
  printf '%s' "$root"
}

# Absolute path under repo root.
burp_path() {
  local root
  root="$(burp_repo_root)" || return 1
  printf '%s/%s' "$root" "${1#/}"
}

burp_core_mcp_sh() {
  burp_path "core/mcp.sh"
}

burp_core_bridge_py() {
  burp_path "core/bridge.py"
}

burp_policy_cli_py() {
  burp_path "core/lib/policy_cli.py"
}
