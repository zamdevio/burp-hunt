#!/usr/bin/env bash
# Repo-level smoke tests (no Burp required for most checks).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/repo.sh
source "$ROOT/scripts/lib/repo.sh"
export BURP_REPO_ROOT="$(burp_export_repo_root)"
# shellcheck source=setup/lib.sh
source "$ROOT/scripts/setup/lib.sh"
# shellcheck source=lib/help.sh
source "$ROOT/scripts/lib/help.sh"

usage() {
  burp_show_help "smoke.sh" "quick sanity checks for repo scripts" \
"./scripts/smoke.sh [--with-burp]

  --with-burp    Also run scripts/check.sh (needs Burp running)"
}

WITH_BURP=0
if burp_wants_help "$@"; then usage; exit 0; fi
while [[ $# -gt 0 ]]; do
  case "$1" in
    --with-burp) WITH_BURP=1; shift ;;
    *) burp_err "Unknown option: $1"; exit 2 ;;
  esac
done

pass=0
fail=0

run_step() {
  local name=$1
  shift
  burp_info "→ $name"
  if "$@"; then
    burp_ok "$name"
    pass=$((pass + 1))
  else
    burp_err "$name FAILED"
    fail=$((fail + 1))
  fi
}

PYTHON="$(burp_resolve_python 2>/dev/null || command -v python3)"

run_step "help.sh --next" "$ROOT/scripts/help.sh" --next
run_step "setup/python.sh --help" "$ROOT/scripts/setup/python.sh" --help
run_step "setup/mcp.sh --help" "$ROOT/scripts/setup/mcp.sh" --help
run_step "setup/mcp.sh --list" "$ROOT/scripts/setup/mcp.sh" --list
run_step "setup/wsl/mcp-firewall.sh --help" "$ROOT/scripts/setup/wsl/mcp-firewall.sh" --help
run_step "setup/mcp-firewall.sh shim --help" "$ROOT/scripts/setup/mcp-firewall.sh" --help
run_step "setup/test_network.sh" "$ROOT/scripts/setup/test_network.sh"
run_step "clean.sh --dry-run" "$ROOT/scripts/clean.sh" --dry-run
run_step "policy_test.sh" "$ROOT/scripts/policy_test.sh"
run_step "policy_cli --help" "$PYTHON" "$(burp_policy_cli_py)" --help
run_step "merge_mcp.py --help" "$PYTHON" "$ROOT/scripts/setup/merge_mcp.py" --help

if [[ "$WITH_BURP" == "1" ]]; then
  run_step "check.sh" "$ROOT/scripts/check.sh"
else
  burp_info "Skip Burp check (use --with-burp)"
fi

echo
burp_info "Smoke summary: $pass passed, $fail failed"
[[ "$fail" -eq 0 ]] || exit 1

burp_info "Running portability verification..."
"$ROOT/scripts/verify-portable.sh"
