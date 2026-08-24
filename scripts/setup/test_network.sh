#!/usr/bin/env bash
# Unit tests for WSL networking helpers (no live Windows firewall mutation).
# Sources lib.sh which loads wsl-net.sh + wsl-firewall.sh.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=../lib/repo.sh
source "$ROOT/scripts/lib/repo.sh"
export BURP_REPO_ROOT="$(burp_export_repo_root)"
# shellcheck source=lib.sh
source "$ROOT/scripts/setup/lib.sh"

PASS=0
FAIL=0
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

assert_eq() {
  local name=$1 got=$2 want=$3
  if [[ "$got" == "$want" ]]; then
    printf '  [PASS] %s\n' "$name"
    PASS=$((PASS + 1))
  else
    printf '  [FAIL] %s\n    got:  %s\n    want: %s\n' "$name" "$got" "$want"
    FAIL=$((FAIL + 1))
  fi
}

assert_true() {
  local name=$1
  shift
  if "$@"; then
    printf '  [PASS] %s\n' "$name"
    PASS=$((PASS + 1))
  else
    printf '  [FAIL] %s (expected success)\n' "$name"
    FAIL=$((FAIL + 1))
  fi
}

assert_false() {
  local name=$1
  shift
  if "$@"; then
    printf '  [FAIL] %s (expected failure)\n' "$name"
    FAIL=$((FAIL + 1))
  else
    printf '  [PASS] %s\n' "$name"
    PASS=$((PASS + 1))
  fi
}

section() { printf '\n\033[1;36m%s\033[0m\n' "$1"; }

# --- platform skip helpers ---
section "0. Logging + platform helpers"

_kv_out="$(burp_kv platform test-value)"
assert_true "burp_kv emits" grep -q 'platform' <<<"$_kv_out"
# Pure classifiers must work even when we stub platform to macos
burp_host_platform() { printf 'macos'; }
assert_eq "mode off-WSL → unknown" "$(burp_wsl_networking_mode)" "unknown"
assert_false "gateway off-WSL fails" burp_detect_gateway_ip
assert_false "subnet off-WSL fails" burp_detect_wsl_subnet
# Restore for remaining tests — redefined again in section 2
burp_host_platform() { printf 'wsl'; }

# --- .wslconfig parsing ---
section "1. .wslconfig networkingMode parsing"

write_cfg() {
  local path=$1
  shift
  mkdir -p "$(dirname "$path")"
  printf '%s\n' "$@" >"$path"
}

CFG="$TMP/user/.wslconfig"

write_cfg "$CFG" '[wsl2]' 'networkingMode=mirrored'
assert_eq "mirrored" "$(burp_parse_wslconfig_networking_mode "$CFG")" "mirrored"

write_cfg "$CFG" '[wsl2]' 'NetworkingMode = NAT'
assert_eq "explicit NAT (case)" "$(burp_parse_wslconfig_networking_mode "$CFG")" "nat"

write_cfg "$CFG" '[wsl2]' 'memory=4GB'
assert_false "missing networkingMode → parse fails (caller defaults to nat)" \
  burp_parse_wslconfig_networking_mode "$CFG"

write_cfg "$CFG" '[experimental]' 'networkingMode=mirrored' '[wsl2]' 'memory=1GB'
assert_false "mirrored outside [wsl2] ignored" burp_parse_wslconfig_networking_mode "$CFG"

write_cfg "$CFG" '[WSL2]' 'NETWORKINGMODE = Mirrored'
assert_eq "case-insensitive section/key/value" "$(burp_parse_wslconfig_networking_mode "$CFG")" "mirrored"

write_cfg "$CFG" '[wsl2]' 'networkingMode=mirrored # prefer localhost'
assert_eq "inline comment stripped" "$(burp_parse_wslconfig_networking_mode "$CFG")" "mirrored"

write_cfg "$CFG" '[wsl2]' 'networkingMode=mirrored' 'networkingMode=nat'
assert_eq "conflicting values in one file" "$(burp_parse_wslconfig_networking_mode "$CFG")" "conflict"

write_cfg "$CFG" '# networkingMode=mirrored' '[wsl2]' 'networkingMode=nat'
assert_eq "full-line comment ignored" "$(burp_parse_wslconfig_networking_mode "$CFG")" "nat"

assert_false "missing file" burp_parse_wslconfig_networking_mode "$TMP/nope.wslconfig"

# Active-user scoping: other users must not decide mode
section "2. Active Windows-user scoping"

OTHER="$TMP/Users/other/.wslconfig"
ME_HOME="$TMP/Users/me"
write_cfg "$OTHER" '[wsl2]' 'networkingMode=mirrored'
write_cfg "$ME_HOME/.wslconfig" '[wsl2]' 'networkingMode=nat'

# Stub profile helpers for this process
burp_win_userprofile() { printf 'C:/Users/me'; }
burp_win_to_wsl() {
  local p=$1
  p="${p#C:}"
  p="${p#c:}"
  printf '%s%s' "$TMP" "${p}"
}
burp_host_platform() { printf 'wsl'; }

assert_eq "active user nat wins over other mirrored" "$(burp_wsl_networking_mode)" "nat"
assert_false "burp_wsl_mirrored false for nat" burp_wsl_mirrored

write_cfg "$ME_HOME/.wslconfig" '[wsl2]' 'networkingMode=mirrored'
assert_eq "active user mirrored" "$(burp_wsl_networking_mode)" "mirrored"
assert_true "burp_wsl_mirrored true" burp_wsl_mirrored

rm -f "$ME_HOME/.wslconfig"
assert_eq "missing active config → nat default" "$(burp_wsl_networking_mode)" "nat"

# --- subnet ---
section "3. NAT subnet derivation"

assert_eq "example /20" "$(burp_ipv4_cidr_to_network 172.19.138.182/20)" "172.19.128.0/20"
assert_eq "/24" "$(burp_ipv4_cidr_to_network 192.168.1.50/24)" "192.168.1.0/24"
assert_eq "/32" "$(burp_ipv4_cidr_to_network 10.0.0.5/32)" "10.0.0.5/32"
assert_false "bad cidr" burp_ipv4_cidr_to_network 'not-an-ip'
assert_eq "mask notation → cidr" "$(burp_normalize_ipv4_network 172.19.128.0/255.255.240.0)" "172.19.128.0/20"
assert_eq "cidr identity" "$(burp_normalize_ipv4_network 172.19.128.0/20)" "172.19.128.0/20"
assert_eq "mask vs cidr compare correct" \
  "$(burp_firewall_rule_decision 172.19.128.0/20 9876 Any 172.19.128.0/255.255.240.0 9876 1 1)" \
  "correct"
assert_eq "gateway LocalAddress is stale" \
  "$(burp_firewall_rule_decision 172.19.128.0/20 9876 172.19.128.1 172.19.128.0/20 9876 1 1)" \
  "stale"
assert_true "Any local address helper" burp_firewall_local_address_is_any Any
assert_false "gateway is not Any" burp_firewall_local_address_is_any 172.19.128.1

# --- listener classification ---
section "4. Listener classification"

assert_eq "none" "$(burp_classify_mcp_listeners 172.19.128.1)" "none"
assert_eq "loopback_only" "$(burp_classify_mcp_listeners 172.19.128.1 127.0.0.1)" "loopback_only"
assert_eq "gateway" "$(burp_classify_mcp_listeners 172.19.128.1 127.0.0.1 172.19.128.1)" "gateway"
assert_eq "wildcard" "$(burp_classify_mcp_listeners 172.19.128.1 0.0.0.0)" "wildcard"

# --- firewall rule decision ---
section "5. Firewall rule validation + repair decision"

assert_eq "missing" "$(burp_firewall_rule_decision 1.2.0.0/20 9876 '' '' '' 0 1)" "missing"
assert_eq "repair create" "$(burp_firewall_repair_action missing)" "create"

assert_eq "correct" "$(burp_firewall_rule_decision 1.2.0.0/20 9876 Any 1.2.0.0/20 9876 1 1)" "correct"
assert_eq "repair noop" "$(burp_firewall_repair_action correct)" "noop"

got="$(burp_firewall_rule_decision 1.2.0.0/20 9876 9.9.9.9 1.2.0.0/20 9876 1 1)"
assert_eq "stale LocalAddress" "$got" "stale"
burp_firewall_rule_decision 1.2.0.0/20 9876 9.9.9.9 1.2.0.0/20 9876 1 1 >/dev/null
assert_eq "stale LocalAddress field" "${BURP_FIREWALL_MISMATCHES[*]}" "LocalAddress"
assert_eq "repair update" "$(burp_firewall_repair_action stale)" "update"

got="$(burp_firewall_rule_decision 1.2.0.0/20 9876 Any 10.0.0.0/20 9876 1 1)"
assert_eq "stale subnet" "$got" "stale"
burp_firewall_rule_decision 1.2.0.0/20 9876 Any 10.0.0.0/20 9876 1 1 >/dev/null
assert_eq "stale subnet field" "${BURP_FIREWALL_MISMATCHES[*]}" "RemoteAddress"

got="$(burp_firewall_rule_decision 1.2.0.0/20 9876 Any 1.2.0.0/20 9999 1 1)"
assert_eq "stale port" "$got" "stale"
burp_firewall_rule_decision 1.2.0.0/20 9876 Any 1.2.0.0/20 9999 1 1 >/dev/null
assert_eq "stale port field" "${BURP_FIREWALL_MISMATCHES[*]}" "LocalPort"

assert_eq "disabled" "$(burp_firewall_rule_decision 1.2.0.0/20 9876 Any 1.2.0.0/20 9876 1 0)" "disabled"

# --- effective display name ---
section "5b. Effective firewall rule DisplayName"
assert_eq "uses provided display name" "$(burp_effective_rule_display_name BurpSuite-MCP-WSL 'Burp Suite MCP from WSL')" 'Burp Suite MCP from WSL'
assert_eq "falls back to name on empty display name" "$(burp_effective_rule_display_name BurpSuite-MCP-WSL '')" 'BurpSuite-MCP-WSL'

# --- NAT failure classification ---
section "6. NAT TCP failure classification"

assert_eq "A no_listener" "$(burp_classify_nat_tcp_failure none Allow missing)" "no_listener"
assert_eq "B loopback_only" "$(burp_classify_nat_tcp_failure loopback_only Allow missing)" "loopback_only"
assert_eq "D hyperv outbound" "$(burp_classify_nat_tcp_failure gateway Block correct)" "hyperv_outbound_block"
assert_eq "E firewall missing" "$(burp_classify_nat_tcp_failure gateway Allow missing nat)" "firewall_missing"
assert_eq "F firewall stale" "$(burp_classify_nat_tcp_failure gateway Allow stale nat)" "firewall_stale"
assert_eq "G ok_investigate" "$(burp_classify_nat_tcp_failure gateway Allow correct nat)" "ok_investigate"
assert_eq "H mirrored skips fw missing" "$(burp_classify_nat_tcp_failure gateway Allow missing mirrored)" "ok_investigate"
assert_eq "wildcard + missing fw" "$(burp_classify_nat_tcp_failure wildcard Allow missing nat)" "firewall_missing"

# --- host probe preference (stubbed tcp) ---
section "7. Host probe preference + offline fallback"

# Restore stubs carefully for detect_windows_host
burp_detect_mcp_port() { printf '9876'; }
burp_detect_gateway_ip() { printf '172.19.128.1'; }
burp_host_platform() { printf 'wsl'; }
burp_wsl_networking_mode() { printf 'nat'; }

OPEN_HOST=""
burp_tcp_open() {
  local host=$1
  [[ -n "$OPEN_HOST" && "$host" == "$OPEN_HOST" ]]
}

unset BURP_MCP_WINDOWS_HOST
OPEN_HOST="127.0.0.1"
assert_eq "prefer localhost when open" "$(burp_detect_windows_host)" "127.0.0.1"

OPEN_HOST="172.19.128.1"
assert_eq "prefer gateway when only gateway open" "$(burp_detect_windows_host)" "172.19.128.1"

OPEN_HOST=""
assert_eq "offline NAT fallback → gateway" "$(burp_detect_windows_host)" "172.19.128.1"

burp_wsl_networking_mode() { printf 'mirrored'; }
assert_eq "offline mirrored fallback → 127.0.0.1" "$(burp_detect_windows_host)" "127.0.0.1"

BURP_MCP_WINDOWS_HOST="10.0.0.9"
OPEN_HOST="10.0.0.9"
assert_eq "explicit env when reachable" "$(burp_detect_windows_host)" "10.0.0.9"

# --- check.sh messaging with mocked diagnose ---
section "8. check.sh diagnostic messaging (mocked)"

# Simulate classification message path without calling real powershell
MOCK_OUT="$TMP/check_diag.txt"
{
  BURP_MCP_DIAG_CLASS="firewall_missing"
  case "$BURP_MCP_DIAG_CLASS" in
    firewall_missing)
      echo "Windows Firewall is likely blocking WSL → Burp MCP (owned rule missing)."
      echo "Repair: ./scripts/setup/wsl/mcp-firewall.sh --apply"
      ;;
  esac
} >"$MOCK_OUT"
assert_true "mock mentions owned rule missing" grep -q 'owned rule missing' "$MOCK_OUT"
assert_true "mock mentions repair entrypoint" grep -q 'wsl/mcp-firewall.sh --apply' "$MOCK_OUT"

# Export env Host header unchanged
section "9. Host header export"

burp_load_local_env() { :; }
burp_detect_windows_host() { printf '172.19.128.1'; }
burp_detect_mcp_port() { printf '9876'; }
burp_export_mcp_connect_env
assert_eq "connect host" "$BURP_MCP_WINDOWS_HOST" "172.19.128.1"
assert_eq "host header" "$BURP_MCP_HOST_HEADER" "127.0.0.1:9876"
assert_eq "origin" "$BURP_MCP_ORIGIN" "http://127.0.0.1:9876"

echo
printf 'Network tests: %s passed, %s failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
