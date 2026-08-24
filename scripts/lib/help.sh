#!/usr/bin/env bash
# Shared help and interactive input helpers for repo-level scripts.
# shellcheck shell=bash

burp_wants_help() {
  for arg in "$@"; do
    case "$arg" in
      -h|--help|help) return 0 ;;
    esac
  done
  return 1
}

burp_show_help() {
  # burp_show_help "script-name" "one-line summary" "usage block"
  local name=$1 summary=$2
  shift 2
  cat <<EOF
${name} — ${summary}

Usage:
$(sed 's/^/  /' <<< "$*")

Options:
  -h, --help    Show this help and exit

Repo docs: maintainer/systems/core/layout.md
EOF
}

# Read y/N confirm. Returns 0 if user accepted.
burp_confirm() {
  local prompt=${1:-"Continue?"}
  local ans
  read -r -p "${prompt} [y/N] " ans || return 1
  case "$ans" in
    y|Y|yes|Yes) return 0 ;;
    *) return 1 ;;
  esac
}

# Validate space-separated 1-based indices or "all". Sets BURP_PICKED_INDICES (0-based).
# Usage: burp_pick_indices "$choice" max_count
burp_pick_indices() {
  local raw=${1:-} max=$2
  BURP_PICKED_INDICES=()

  raw="${raw#"${raw%%[![:space:]]*}"}"
  raw="${raw%"${raw##*[![:space:]]}"}"

  if [[ -z "$raw" ]]; then
    echo "Empty choice — enter numbers (e.g. 1 3) or 'all'" >&2
    return 1
  fi

  if [[ "$raw" == "all" ]]; then
    local i
    for ((i = 0; i < max; i++)); do
      BURP_PICKED_INDICES+=("$i")
    done
    return 0
  fi

  local n idx
  for n in $raw; do
    case "$n" in
      y|Y|n|N|yes|Yes|no|No)
        echo "'$n' is a yes/no answer — pick target numbers first (then confirm separately)" >&2
        return 1
        ;;
    esac
    if [[ ! "$n" =~ ^[0-9]+$ ]]; then
      echo "Invalid choice: '$n' (use numbers 1-$max or 'all')" >&2
      return 1
    fi
    idx=$((n - 1))
    if [[ "$idx" -lt 0 || "$idx" -ge "$max" ]]; then
      echo "Out of range: $n (valid: 1-$max)" >&2
      return 1
    fi
    BURP_PICKED_INDICES+=("$idx")
  done

  if [[ ${#BURP_PICKED_INDICES[@]} -eq 0 ]]; then
    echo "No targets selected" >&2
    return 1
  fi
  return 0
}

# Interactive pick with retries. Sets BURP_PICKED_INDICES.
burp_prompt_pick() {
  local max=$1 prompt=${2:-"Choice (numbers or 'all'):"}
  local choice attempts=0 max_attempts=3

  while (( attempts < max_attempts )); do
    if ! read -r -p "$prompt " choice; then
      echo "Aborted (no input)" >&2
      return 1
    fi
    if burp_pick_indices "$choice" "$max"; then
      return 0
    fi
    attempts=$((attempts + 1))
    if (( attempts < max_attempts )); then
      echo "Try again ($attempts/$max_attempts)" >&2
    fi
  done
  echo "Too many invalid attempts" >&2
  return 1
}
