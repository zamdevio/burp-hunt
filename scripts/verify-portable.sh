#!/usr/bin/env bash
# Verify repo scripts resolve paths portably (any user, clone path, repo name).
set -euo pipefail

_REAL_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=setup/lib.sh
source "$_REAL_ROOT/scripts/setup/lib.sh"
# shellcheck source=lib/help.sh
source "$_REAL_ROOT/scripts/lib/help.sh"

usage() {
  burp_show_help "verify-portable.sh" "portability checks before commit or share" \
"./scripts/verify-portable.sh

Checks:
  • No hardcoded /home/<user>/ paths in scripts/, core/, config/
  • Repo root discovery from scripts/, core/, and a symlinked clone path
  • smoke.sh from symlinked path"
}

if burp_wants_help "$@"; then usage; exit 0; fi

pass=0
fail=0

check() {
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

# --- 1. No hardcoded home paths in infra ---
check_hardcoded_homes() {
  local hits
  if command -v rg >/dev/null 2>&1; then
    hits="$(rg -n '/home/[A-Za-z0-9._-]+/' \
      "$_REAL_ROOT/scripts" "$_REAL_ROOT/core" "$_REAL_ROOT/config" \
      --glob '*.sh' --glob '*.py' --glob '*.json' --glob '*.example' 2>/dev/null || true)"
  else
    hits="$(grep -rEn '/home/[A-Za-z0-9._-]+/' \
      "$_REAL_ROOT/scripts" "$_REAL_ROOT/core" "$_REAL_ROOT/config" \
      --include='*.sh' --include='*.py' --include='*.json' --include='*.example' 2>/dev/null || true)"
  fi
  if [[ -n "$hits" ]]; then
    burp_err "Hardcoded /home/... paths found:"
    printf '%s\n' "$hits"
    return 1
  fi
  return 0
}

# --- 2. Repo root from various anchors ---
check_root_from_scripts() {
  unset BURP_REPO_ROOT
  local root
  BURP_REPO_ANCHOR="$_REAL_ROOT/scripts/check.sh"
  root="$(burp_repo_root)"
  [[ "$root" == "$_REAL_ROOT" ]]
}

check_root_from_core() {
  unset BURP_REPO_ROOT
  BURP_REPO_ANCHOR="$_REAL_ROOT/core/mcp.sh"
  root="$(burp_repo_root)"
  [[ "$root" == "$_REAL_ROOT" ]]
}

check_root_from_nested_setup() {
  unset BURP_REPO_ROOT
  local root
  BURP_REPO_ANCHOR="$_REAL_ROOT/scripts/setup/mcp.sh"
  root="$(burp_repo_root)"
  [[ "$root" == "$_REAL_ROOT" ]]
}

# --- 3. Symlinked clone (simulates different path/name) ---
check_symlink_smoke() {
  local link_dir link_path resolved
  link_dir="$(mktemp -d)"
  link_path="$link_dir/portable-burp-test"
  ln -s "$_REAL_ROOT" "$link_path"
  (
    unset BURP_REPO_ROOT
    cd "$link_path"
    ./scripts/policy_test.sh >/dev/null
    ./scripts/setup/mcp.sh --list >/dev/null
    # shellcheck source=lib/repo.sh
    source "$link_path/scripts/lib/repo.sh"
    BURP_REPO_ANCHOR="$link_path/scripts/smoke.sh"
    resolved="$(burp_repo_root)"
    [[ "$(readlink -f "$resolved")" == "$(readlink -f "$_REAL_ROOT")" ]]
  ) || {
    rm -rf "$link_dir"
    return 1
  }
  rm -rf "$link_dir"
  return 0
}

# --- 4. MCP config uses workspace placeholder in repo ---
check_cursor_mcp_json() {
  local f="$_REAL_ROOT/.cursor/mcp.json"
  [[ -f "$f" ]] || return 0
  grep -q '\${workspaceFolder}/core/mcp.sh' "$f"
}

check_mcp_rejects_invalid_choice() {
  # shellcheck source=lib/help.sh
  source "$_REAL_ROOT/scripts/lib/help.sh"
  if burp_pick_indices "y" 6 2>/dev/null; then
    burp_err "burp_pick_indices should reject 'y'"
    return 1
  fi
  if ! burp_pick_indices "1 3" 6 2>/dev/null; then
    burp_err "burp_pick_indices should accept '1 3'"
    return 1
  fi
  [[ ${#BURP_PICKED_INDICES[@]} -eq 2 ]]
}

check_mcp_dry_run_all() {
  local out
  out="$(./scripts/setup/mcp.sh --dry-run --all -y 2>&1)"
  printf '%s' "$out" | grep -q "Applying:"
  printf '%s' "$out" | grep -q "Configured"
}

check_env_dry_run_write() {
  local out
  out="$(./scripts/setup/env.sh --write --dry-run -y 2>&1)"
  printf '%s' "$out" | grep -q "Planned local.env updates"
  printf '%s' "$out" | grep -q "dry-run"
}

check_env_inventory() {
  local out
  out="$(./scripts/setup/env.sh 2>&1)"
  printf '%s' "$out" | grep -q "Machine inventory"
  printf '%s' "$out" | grep -q "repo"
}

check_burp_help() {
  ./scripts/setup/burp/main.sh --help >/dev/null
}

check_burp_windows_templates() {
  local d="$_REAL_ROOT/scripts/setup/platforms/windows"
  local stage="$_REAL_ROOT/scripts/setup/platforms/staging/burp"
  local unix="$_REAL_ROOT/scripts/setup/platforms/unix"
  [[ -f "$d/burpsuite.bat.tmpl" ]]
  [[ -f "$d/burpsuite-exe.bat.tmpl" ]]
  [[ -f "$d/burpsuite-hidden.vbs" ]]
  [[ -f "$d/icon.ico" ]]
  [[ -f "$d/README.md" ]]
  [[ -f "$stage/README.md" ]]
  [[ -f "$unix/burpsuite.sh.tmpl" ]]
  [[ -f "$_REAL_ROOT/scripts/setup/platforms/README.md" ]]
  [[ -f "$_REAL_ROOT/scripts/setup/burp/main.sh" ]]
  [[ -f "$_REAL_ROOT/scripts/setup/wsl/net.sh" ]]
  [[ -f "$_REAL_ROOT/scripts/setup/wsl/firewall.sh" ]]
  [[ -f "$_REAL_ROOT/scripts/setup/wsl/mcp-firewall.sh" ]]
  [[ -f "$_REAL_ROOT/scripts/setup/wsl/mcp-firewall.ps1" ]]
  [[ -f "$_REAL_ROOT/scripts/setup/mcp-firewall.sh" ]]
}

check_burp_verify_missing_home() {
  local out rc=0
  out="$(./scripts/setup/burp/main.sh --check --burp-home '/mnt/c/Users/Public/BurpSuite-missing-verify-test' 2>&1)" || rc=$?
  [[ "$rc" -ne 0 ]]
  printf '%s' "$out" | grep -qiE 'missing|No burpsuite|error'
}

check "mcp.sh rejects invalid choice (y)" check_mcp_rejects_invalid_choice
check "mcp.sh dry-run --all -y applies targets" check_mcp_dry_run_all
check "env.sh inventory prints" check_env_inventory
check "env.sh --write --dry-run -y" check_env_dry_run_write
check "burp/main.sh --help" check_burp_help
check "burp windows templates present" check_burp_windows_templates
check "burp/main.sh --check fails on missing home" check_burp_verify_missing_home
check "no hardcoded /home paths" check_hardcoded_homes
check "repo root from scripts/" check_root_from_scripts
check "repo root from core/" check_root_from_core
check "repo root from scripts/setup/" check_root_from_nested_setup
check "smoke from symlinked path" check_symlink_smoke
check "repo .cursor/mcp.json uses workspaceFolder" check_cursor_mcp_json

echo
burp_info "Portable verify: $pass passed, $fail failed"
[[ "$fail" -eq 0 ]]
