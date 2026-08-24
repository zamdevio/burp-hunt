#!/usr/bin/env bash
# Run core/lib/policy_test.py (no Burp required).
set -euo pipefail

ROOT="$(burp_export_repo_root 2>/dev/null)" || {
  ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  # shellcheck source=lib/repo.sh
  source "$ROOT/scripts/lib/repo.sh"
  ROOT="$(burp_export_repo_root)"
}
# shellcheck source=setup/lib.sh
source "$ROOT/scripts/setup/lib.sh"
# shellcheck source=lib/help.sh
source "$ROOT/scripts/lib/help.sh"

usage() {
  burp_show_help "policy_test.sh" "unit tests for project policy engine" \
"./scripts/policy_test.sh"
}

if burp_wants_help "$@"; then usage; exit 0; fi

PYTHON="$(burp_resolve_python)" || {
  burp_err "No Python found. Run: ./scripts/setup/python.sh"
  exit 1
}

cd "$ROOT"
export PYTHONPATH="$ROOT/core${PYTHONPATH:+:$PYTHONPATH}"
exec "$PYTHON" core/lib/policy_test.py
