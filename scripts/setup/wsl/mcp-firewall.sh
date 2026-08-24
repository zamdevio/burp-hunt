#!/usr/bin/env bash
# Diagnose / apply the single repo-owned Windows Firewall rule for WSL NAT → Burp MCP.
# WSL-only. On macOS / Linux / native Windows this exits 0 with [SKIP].
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../lib.sh
source "$SCRIPT_DIR/../lib.sh"
# shellcheck source=../../lib/help.sh
source "$SCRIPT_DIR/../../lib/help.sh"

usage() {
  cat <<'EOF'
mcp-firewall.sh — WSL NAT → Burp MCP Windows Firewall helper (WSL only)

Usage:
  ./scripts/setup/wsl/mcp-firewall.sh --diagnose
  ./scripts/setup/wsl/mcp-firewall.sh --whatif
  ./scripts/setup/wsl/mcp-firewall.sh --apply
  ./scripts/setup/wsl/mcp-firewall.sh --apply --elevate

Options:
  --diagnose        Read-only JSON diagnosis (default)
  --whatif          Show create/update/cleanup plan without mutating
  --apply           Create/update owned rule BurpSuite-MCP-WSL + remove legacy
  --elevate         With --apply: launch elevated PowerShell via UAC
  -y, --yes         With --apply: skip confirmation (still needs Admin/UAC)
  -h, --help        This help

Owned rule (one name; idempotent):
  Name/DisplayName: BurpSuite-MCP-WSL
  Direction:        Inbound Allow TCP
  LocalAddress:     Any   (gateway-only often fails on WSL NAT)
  RemoteAddress:    current WSL NAT CIDR
  LocalPort:        BURP_MCP_PORT (default 9876)

Apply also removes legacy troubleshooting rules:
  BurpSuite-MCP-WSL-HostAny, BurpSuite-MCP-WSL-vEth, BurpSuite-MCP-WSL-HyperV

Networking modes:
  nat       — owned host rule is required when TCP to gateway fails
  mirrored  — prefer 127.0.0.1; --apply is usually a no-op / cleanup only

Platform: WSL only. On macOS / native Linux / Windows the script skips cleanly.

Examples:
  ./scripts/setup/wsl/mcp-firewall.sh --diagnose
  ./scripts/setup/wsl/mcp-firewall.sh --apply --elevate -y
  BURP_LOG_DEBUG=1 ./scripts/setup/wsl/mcp-firewall.sh --diagnose
EOF
}

ACTION="Diagnose"
ELEVATE=0
ASSUME_YES=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help|help) usage; exit 0 ;;
    --diagnose) ACTION="Diagnose" ;;
    --whatif) ACTION="WhatIf" ;;
    --apply) ACTION="Apply" ;;
    --elevate) ELEVATE=1 ;;
    -y|--yes) ASSUME_YES=1 ;;
    *) burp_err "Unknown option: $1"; usage >&2; exit 1 ;;
  esac
  shift
done

if ! burp_require_wsl "mcp-firewall"; then
  exit 0
fi

burp_load_local_env
GATEWAY="$(burp_detect_gateway_ip || true)"
SUBNET="$(burp_detect_wsl_subnet || true)"
PORT="$(burp_detect_mcp_port)"
MODE="$(burp_wsl_networking_mode 2>/dev/null || echo unknown)"
PS1_PATH="$(burp_mcp_firewall_ps1)"
WIN_PS1="$(burp_wsl_to_win "$PS1_PATH")" || {
  burp_err "Cannot convert firewall script path to Windows"
  burp_kv "wsl path" "$PS1_PATH"
  exit 1
}

burp_info "WSL → Windows MCP firewall"
burp_kv "action" "$ACTION"
burp_kv "networking mode" "$MODE"
burp_kv "gateway" "${GATEWAY:-(undetected)}"
burp_kv "subnet" "${SUBNET:-(undetected)}"
burp_kv "port" "$PORT"
burp_kv "owned rule" "$BURP_MCP_FIREWALL_RULE_NAME"
burp_kv "expected LocalAddress" "Any"
burp_kv "helper" "$WIN_PS1"
printf '\n'

if [[ -z "$GATEWAY" || -z "$SUBNET" ]]; then
  burp_err "Cannot detect WSL gateway/subnet (ip route / ip addr)"
  exit 1
fi

if [[ ! -f "$PS1_PATH" ]]; then
  burp_err "Missing: $PS1_PATH"
  exit 1
fi

if [[ "$MODE" == "mirrored" && "$ACTION" != "Diagnose" ]]; then
  burp_warn "WSL mode is mirrored — NAT firewall rule is usually unnecessary"
  burp_kv "note" "--apply still cleans legacy rules and refreshes the owned rule if present"
fi

print_manual_command() {
  cat <<EOF

Administrator PowerShell (copy/paste):

  powershell.exe -NoProfile -ExecutionPolicy Bypass -File '$WIN_PS1' \`
    -Action Apply -Gateway $GATEWAY -Subnet $SUBNET -Port $PORT \`
    -RuleName $BURP_MCP_FIREWALL_RULE_NAME

Or from WSL (UAC prompt):
  ./scripts/setup/wsl/mcp-firewall.sh --apply --elevate -y
EOF
  burp_print_burp_mcp_server_guide "$PORT"
}

run_ps() {
  local action=$1
  burp_debug "powershell -File $WIN_PS1 -Action $action"
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$WIN_PS1" \
    -Action "$action" \
    -Gateway "$GATEWAY" \
    -Subnet "$SUBNET" \
    -Port "$PORT" \
    -RuleName "$BURP_MCP_FIREWALL_RULE_NAME" \
    | tr -d '\r\0'
}

run_elevated_apply() {
  local arglist win_tmp_ps1
  # Elevated PowerShell often cannot read \\wsl.localhost\... — stage on Windows disk.
  win_tmp_ps1="$(powershell.exe -NoProfile -Command '
$src = "'"${WIN_PS1}"'"
$dst = Join-Path $env:TEMP "burpsuite-mcp-firewall.ps1"
Copy-Item -LiteralPath $src -Destination $dst -Force
Write-Output $dst
' 2>/dev/null | tr -d '\r\0' | tail -n1)"
  if [[ -z "$win_tmp_ps1" ]]; then
    burp_err "Could not stage firewall script to Windows TEMP"
    return 1
  fi
  burp_kv "elevated helper" "$win_tmp_ps1"
  arglist="-NoProfile -ExecutionPolicy Bypass -File \"${win_tmp_ps1}\" -Action Apply -Gateway ${GATEWAY} -Subnet ${SUBNET} -Port ${PORT} -RuleName ${BURP_MCP_FIREWALL_RULE_NAME}"
  burp_debug "UAC Start-Process: $arglist"
  powershell.exe -NoProfile -Command \
    "Start-Process -FilePath powershell.exe -Verb RunAs -Wait -ArgumentList '${arglist}'"
}

case "$ACTION" in
  Diagnose|WhatIf)
    burp_info "Running Windows PowerShell (${ACTION})…"
    out="$(run_ps "$ACTION")" || true
    if [[ -z "$out" ]]; then
      burp_err "PowerShell helper produced no output"
      exit 1
    fi
    printf '%s\n' "$out"
    if [[ "$ACTION" == "Diagnose" ]] && command -v python3 >/dev/null 2>&1; then
      printf '%s' "$out" | python3 -c "
import json, sys
d = json.load(sys.stdin)
print()
print('classification:', d.get('classification'))
listeners = ', '.join(d.get('listeners') or []) or '(none)'
print('listeners:', listeners)
print('listener_class:', d.get('listener_class'))
print('hyperv_outbound:', d.get('hyperv_outbound'))
r = d.get('rule') or {}
print('rule:', r.get('decision'), 'exists=' + str(r.get('exists')), 'enabled=' + str(r.get('enabled')))
print('rule name:', r.get('name'), 'DisplayName:', r.get('display_name'))
print('LocalAddress:', r.get('local_address'), '(expected Any)')
print('InterfaceAlias:', r.get('interface_alias'))
print('EnforcementStatus:', r.get('enforcement'))
leg = d.get('legacy_rules') or {}
if leg.get('host') or leg.get('hyperv'):
    print('legacy to remove:', ', '.join((leg.get('host') or []) + (leg.get('hyperv') or [])))
if r.get('mismatches'):
    print('mismatches:', ', '.join(r['mismatches']))
" 2>/dev/null || true
    fi
    ;;
  Apply)
    if [[ "$ASSUME_YES" -ne 1 ]]; then
      if [[ -t 0 ]]; then
        if ! burp_confirm "Create/update owned rule $BURP_MCP_FIREWALL_RULE_NAME (LocalAddress=Any) + remove legacy"; then
          burp_info "Declined — no changes made"
          print_manual_command
          exit 0
        fi
      else
        burp_err "No TTY — pass -y for non-interactive apply (still requires Admin)"
        print_manual_command
        exit 1
      fi
    fi

    if [[ "$ELEVATE" -eq 1 ]]; then
      burp_info "Requesting Administrator elevation (UAC)…"
      if ! run_elevated_apply; then
        burp_err "Elevated apply failed or was cancelled"
        print_manual_command
        exit 1
      fi
      burp_ok "Elevated apply finished (UAC)"
      burp_info "Post-apply diagnose (read-only)…"
      diag_json="$(run_ps "Diagnose" 2>/dev/null || true)"
      if [[ -n "$diag_json" ]]; then
        if command -v python3 >/dev/null 2>&1; then
          python3 -c '
import json,sys
d=json.loads(sys.stdin.read() or "{}")
rule=d.get("rule") or {}
leg=d.get("legacy_rules") or {}
print("post classification:", d.get("classification"))
print("post local_address:", rule.get("local_address"))
print("post rule decision:", rule.get("decision"))
print("post legacy host rules:", ", ".join(leg.get("host") or []))
print("post legacy hyperv rules:", ", ".join(leg.get("hyperv") or []))
' <<<"$diag_json"
        else
          printf '%s\n' "$diag_json"
        fi
      fi
    else
      burp_info "Applying rule in current PowerShell (must be Administrator)…"
      if ! out="$(run_ps Apply 2>&1)"; then
        burp_err "Apply failed (need Administrator shell, or pass --elevate)"
        printf '%s\n' "$out" >&2
        print_manual_command
        exit 1
      fi
      printf '%s\n' "$out"
    fi

    burp_info "Re-testing TCP ${GATEWAY}:${PORT}…"
    if burp_tcp_open "$GATEWAY" "$PORT" 3; then
      burp_ok "TCP ${GATEWAY}:${PORT} reachable from WSL"
    else
      burp_warn "TCP still closed — Burp may be stopped or bound only on 127.0.0.1"
      burp_print_burp_mcp_server_guide "$PORT"
      exit 2
    fi
    ;;
esac
