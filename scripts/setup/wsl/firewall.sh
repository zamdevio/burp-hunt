#!/usr/bin/env bash
# WSL → Windows Burp MCP firewall helpers (sourced by scripts/setup/lib.sh).
# CLI: ./scripts/setup/wsl/mcp-firewall.sh
# Pure classifiers work anywhere (for tests); Windows IO is WSL-only.
# shellcheck shell=bash

BURP_MCP_FIREWALL_RULE_NAME="${BURP_MCP_FIREWALL_RULE_NAME:-BurpSuite-MCP-WSL}"

# Classify Windows listeners for MCP port.
# Args: gateway_ip, then zero or more LocalAddress values.
# Prints: none | loopback_only | gateway | wildcard
burp_classify_mcp_listeners() {
  local gateway=$1
  shift
  local addr has_any=0 has_loopback=0 has_gateway=0 has_wildcard=0
  for addr in "$@"; do
    [[ -n "$addr" ]] || continue
    has_any=1
    case "$addr" in
      127.0.0.1|::1) has_loopback=1 ;;
      0.0.0.0|::|\*|\[::\]) has_wildcard=1 ;;
      *)
        if [[ -n "$gateway" && "$addr" == "$gateway" ]]; then
          has_gateway=1
        fi
        ;;
    esac
  done
  if [[ "$has_any" -eq 0 ]]; then
    printf 'none'
  elif [[ "$has_wildcard" -eq 1 ]]; then
    printf 'wildcard'
  elif [[ "$has_gateway" -eq 1 ]]; then
    printf 'gateway'
  elif [[ "$has_loopback" -eq 1 ]]; then
    printf 'loopback_only'
  else
    printf 'gateway'
  fi
}

# True when LocalAddress is the Any wildcard (required for reliable WSL NAT → host).
burp_firewall_local_address_is_any() {
  local v=${1:-}
  case "${v,,}" in
    any|\*) return 0 ;;
    *) return 1 ;;
  esac
}

# Compare owned firewall rule fields to expected NAT scope.
# Expected LocalAddress is Any (gateway-only often NotApplicable on WSL NAT).
# Prints: missing | correct | stale | disabled
# Sets BURP_FIREWALL_MISMATCHES when stale/disabled.
# Args: exp_subnet exp_port act_gw act_subnet act_port exists [enabled]
burp_firewall_rule_decision() {
  local exp_subnet=$1 exp_port=$2
  local act_local=$3 act_subnet=$4 act_port=$5
  local exists=$6 enabled=${7:-1}
  local norm_exp_subnet norm_act_subnet
  BURP_FIREWALL_MISMATCHES=()
  if [[ "$exists" != "1" ]]; then
    printf 'missing'
    return 0
  fi
  if [[ "$enabled" != "1" ]]; then
    BURP_FIREWALL_MISMATCHES+=("enabled")
  fi
  if ! burp_firewall_local_address_is_any "$act_local"; then
    BURP_FIREWALL_MISMATCHES+=("LocalAddress")
  fi
  norm_exp_subnet="$(burp_normalize_ipv4_network "$exp_subnet" 2>/dev/null || printf '%s' "$exp_subnet")"
  norm_act_subnet="$(burp_normalize_ipv4_network "$act_subnet" 2>/dev/null || printf '%s' "$act_subnet")"
  [[ "$norm_act_subnet" == "$norm_exp_subnet" ]] || BURP_FIREWALL_MISMATCHES+=("RemoteAddress")
  [[ "$act_port" == "$exp_port" ]] || BURP_FIREWALL_MISMATCHES+=("LocalPort")
  if [[ "${#BURP_FIREWALL_MISMATCHES[@]}" -gt 0 ]]; then
    if [[ "$enabled" != "1" && "${#BURP_FIREWALL_MISMATCHES[@]}" -eq 1 ]]; then
      printf 'disabled'
    else
      printf 'stale'
    fi
    return 0
  fi
  printf 'correct'
}

# Map diagnose inputs → classification for NAT TCP failures.
# Args: listener_class hyperv_outbound rule_decision [networking_mode]
burp_classify_nat_tcp_failure() {
  local listener_class=$1
  local hyperv_outbound=$2
  local rule_decision=$3
  local net_mode=${4:-nat}
  case "$listener_class" in
    none) printf 'no_listener'; return 0 ;;
    loopback_only) printf 'loopback_only'; return 0 ;;
  esac
  case "${hyperv_outbound,,}" in
    block|blocked|deny|denied)
      printf 'hyperv_outbound_block'
      return 0
      ;;
  esac
  # Mirrored mode does not need the NAT host rule.
  if [[ "$net_mode" == "mirrored" ]]; then
    printf 'ok_investigate'
    return 0
  fi
  case "$rule_decision" in
    missing) printf 'firewall_missing'; return 0 ;;
    stale) printf 'firewall_stale'; return 0 ;;
    disabled) printf 'firewall_disabled'; return 0 ;;
    correct) printf 'ok_investigate'; return 0 ;;
  esac
  printf 'ok_investigate'
}

# Repair action for owned rule: create | update | noop
burp_firewall_repair_action() {
  case "$1" in
    missing) printf 'create' ;;
    stale|disabled) printf 'update' ;;
    *) printf 'noop' ;;
  esac
}

# Prefer a non-empty DisplayName; fall back to the rule Name.
burp_effective_rule_display_name() {
  local rule_name=$1 rule_display_name=${2:-}
  if [[ -n "$rule_display_name" ]]; then
    printf '%s' "$rule_display_name"
  else
    printf '%s' "$rule_name"
  fi
}

# Human checklist: Burp MCP must listen on 0.0.0.0 for NAT; disable extension to edit Advanced.
burp_print_burp_mcp_server_guide() {
  local port=${1:-9876}
  printf '\n'
  burp_info "Burp MCP (Windows) — user steps (scripts cannot set these)"
  cat <<EOF
  1. Install + enable the PortSwigger MCP extension in Burp.
  2. Set MCP server host to 0.0.0.0 and port ${port} (Advanced → Server).
     Required for classic WSL NAT so Linux can reach the Windows gateway.
     Mirrored WSL can often use 127.0.0.1, but 0.0.0.0 works for both.
  3. To change Advanced → Server info later: disable the MCP extension first,
     edit host/port, then re-enable. Editing while enabled can fail silently.
  4. Keep HTTP Host/Origin as 127.0.0.1:${port} (the bridge does this).
EOF
}

burp_mcp_firewall_ps1() {
  printf '%s/scripts/setup/wsl/mcp-firewall.ps1' "$(burp_repo_root)"
}

# Run mcp-firewall.ps1 (WSL only). Extra args after discovered gateway/subnet/port.
burp_mcp_firewall_ps() {
  local ps1 win_ps1 gateway subnet port
  if ! burp_is_wsl; then
    burp_skip "Windows firewall helper" "requires WSL (platform=$(burp_host_platform))"
    return 1
  fi
  ps1="$(burp_mcp_firewall_ps1)"
  if [[ ! -f "$ps1" ]]; then
    burp_err "Missing firewall helper: $ps1"
    return 1
  fi
  if ! command -v powershell.exe >/dev/null 2>&1; then
    burp_err "powershell.exe not found — need WSL with a Windows host"
    return 1
  fi
  gateway="$(burp_detect_gateway_ip || true)"
  subnet="$(burp_detect_wsl_subnet || true)"
  port="$(burp_detect_mcp_port)"
  if [[ -z "$gateway" || -z "$subnet" ]]; then
    burp_err "Cannot detect WSL gateway/subnet for firewall helper"
    burp_kv "gateway" "${gateway:-(empty)}"
    burp_kv "subnet" "${subnet:-(empty)}"
    return 1
  fi
  if ! win_ps1="$(burp_wsl_to_win "$ps1")"; then
    burp_err "Cannot convert firewall script path to Windows path"
    burp_kv "wsl path" "$ps1"
    return 1
  fi
  burp_debug "powershell -File $win_ps1 -Gateway $gateway -Subnet $subnet -Port $port $*"
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$win_ps1" \
    -Gateway "${gateway}" \
    -Subnet "${subnet}" \
    -Port "${port}" \
    -RuleName "$BURP_MCP_FIREWALL_RULE_NAME" \
    "$@" 2>/dev/null | tr -d '\r\0'
}

# Human diagnosis for WSL→Windows MCP TCP failure (read-only).
# Sets BURP_MCP_DIAG_CLASS. No-ops with skip message off WSL.
burp_diagnose_mcp_tcp_failure() {
  local port gateway subnet json mode
  local listener_class hyperv_outbound rule_decision classification
  local listeners_raw rule_exists rule_enabled act_gw act_subnet act_port
  local rule_name rule_display_name hyperv_vm_setting legacy_host legacy_hyperv
  local -a listener_addrs=()

  if ! burp_is_wsl; then
    burp_skip "Windows-side MCP diagnosis" "requires WSL (platform=$(burp_host_platform))"
    BURP_MCP_DIAG_CLASS="unsupported_platform"
    return 0
  fi

  port="$(burp_detect_mcp_port)"
  gateway="$(burp_detect_gateway_ip || true)"
  subnet="$(burp_detect_wsl_subnet || true)"
  mode="$(burp_wsl_networking_mode 2>/dev/null || echo unknown)"

  printf '\n'
  burp_info "Windows-side diagnosis (read-only)"
  burp_kv "platform" "wsl"
  burp_kv "WSL networking mode" "$mode"
  burp_kv "connect target" "${gateway:-?}:${port}"
  burp_kv "WSL NAT subnet" "${subnet:-"(unknown)"}"
  burp_kv "HTTP Host header" "127.0.0.1:${port}"
  burp_kv "owned rule name" "$BURP_MCP_FIREWALL_RULE_NAME"
  burp_kv "expected LocalAddress" "Any"

  if [[ -z "$gateway" || -z "$subnet" ]]; then
    burp_warn "Cannot derive gateway/subnet — check WSL routing (ip route / ip addr)"
    BURP_MCP_DIAG_CLASS="ok_investigate"
    return 0
  fi

  if ! command -v powershell.exe >/dev/null 2>&1; then
    burp_warn "powershell.exe unavailable — cannot inspect Windows listeners/firewall"
    BURP_MCP_DIAG_CLASS="ok_investigate"
    return 0
  fi

  burp_info "Querying Windows listeners + firewall rule…"
  json="$(burp_mcp_firewall_ps -Action Diagnose 2>/dev/null || true)"
  if [[ -z "$json" ]] || ! printf '%s' "$json" | grep -q '"classification"'; then
    burp_warn "Windows diagnose helper returned no usable JSON"
    burp_kv "next" "./scripts/setup/wsl/mcp-firewall.sh --diagnose"
    BURP_MCP_DIAG_CLASS="ok_investigate"
    return 0
  fi

  if command -v python3 >/dev/null 2>&1; then
    eval "$(printf '%s' "$json" | python3 -c '
import json,sys,shlex
d=json.load(sys.stdin)
def emit(k,v):
    print(f"{k}={shlex.quote(str(v) if v is not None else "")}")
emit("listener_class", d.get("listener_class",""))
emit("hyperv_outbound", d.get("hyperv_outbound",""))
emit("classification", d.get("classification",""))
emit("rule_exists", 1 if (d.get("rule") or {}).get("exists") else 0)
emit("rule_enabled", 1 if (d.get("rule") or {}).get("enabled") else 0)
emit("rule_name", (d.get("rule") or {}).get("name") or "")
emit("rule_display_name", (d.get("rule") or {}).get("display_name") or "")
emit("act_gw", (d.get("rule") or {}).get("local_address") or "")
emit("act_subnet", (d.get("rule") or {}).get("remote_address") or "")
emit("act_port", (d.get("rule") or {}).get("local_port") or "")
emit("interface_alias", (d.get("rule") or {}).get("interface_alias") or "")
emit("enforcement", (d.get("rule") or {}).get("enforcement") or "")
emit("hyperv_vm_setting", d.get("hyperv_vm_setting",""))
leg = d.get("legacy_rules") or {}
emit("legacy_host", " ".join(leg.get("host") or []))
emit("legacy_hyperv", " ".join(leg.get("hyperv") or []))
emit("listeners_raw", " ".join(d.get("listeners") or []))
emit("mismatches", " ".join((d.get("rule") or {}).get("mismatches") or []))
')"
  else
    classification="$(printf '%s' "$json" | sed -n 's/.*"classification"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n1)"
    listener_class="$(printf '%s' "$json" | sed -n 's/.*"listener_class"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n1)"
    hyperv_outbound="$(printf '%s' "$json" | sed -n 's/.*"hyperv_outbound"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n1)"
  fi

  # shellcheck disable=SC2154
  : "${listener_class:=}" "${hyperv_outbound:=}" "${classification:=}"
  : "${rule_exists:=0}" "${rule_enabled:=1}" "${act_gw:=}" "${act_subnet:=}" "${act_port:=}"
  : "${listeners_raw:=}" "${mismatches:=}"
  : "${rule_name:=${BURP_MCP_FIREWALL_RULE_NAME}}"
  : "${rule_display_name:=}"
  : "${hyperv_vm_setting:=}" "${legacy_host:=}" "${legacy_hyperv:=}"
  : "${interface_alias:=}" "${enforcement:=}"

  rule_display_name="$(burp_effective_rule_display_name "$rule_name" "$rule_display_name")"

  if [[ -n "$listeners_raw" ]]; then
    # shellcheck disable=SC2206
    listener_addrs=($listeners_raw)
  fi
  if [[ -z "$listener_class" ]]; then
    listener_class="$(burp_classify_mcp_listeners "$gateway" "${listener_addrs[@]}")"
  fi

  rule_decision="$(burp_firewall_rule_decision \
    "$subnet" "$port" \
    "${act_gw:-}" "${act_subnet:-}" "${act_port:-}" \
    "${rule_exists:-0}" "${rule_enabled:-1}")"
  # InterfaceAlias / EnforcementStatus come from Windows; treat as hard stale.
  if [[ -n "${interface_alias:-}" && "${interface_alias,,}" != "any" && "$interface_alias" != "*" ]]; then
    BURP_FIREWALL_MISMATCHES+=("InterfaceAlias")
    rule_decision="stale"
  fi
  if [[ "${enforcement,,}" == "notapplicable" ]]; then
    BURP_FIREWALL_MISMATCHES+=("EnforcementStatus")
    rule_decision="stale"
  fi
  if [[ -z "$classification" || "$classification" == "ok" ]]; then
    classification="$(burp_classify_nat_tcp_failure "$listener_class" "${hyperv_outbound:-Allow}" "$rule_decision" "$mode")"
  fi
  # Prefer mode-aware bash classification when mirrored (PS helper is NAT-oriented).
  if [[ "$mode" == "mirrored" && "$classification" == "firewall_missing" ]]; then
    classification="ok_investigate"
  fi
  # If PS said ok but interface/enforcement is bad, trust bash stale path.
  if [[ "$rule_decision" == "stale" && "$classification" == "ok" ]]; then
    classification="firewall_stale"
  fi
  BURP_MCP_DIAG_CLASS="$classification"

  printf '\n'
  burp_info "Diagnosis summary"
  burp_kv "listeners" "${listeners_raw:-"(none)"}"
  burp_kv "listener class" "$listener_class"
  burp_kv "Hyper-V outbound" "${hyperv_outbound:-unknown}"
  [[ -n "$hyperv_vm_setting" ]] && burp_kv "Hyper-V VM setting" "$hyperv_vm_setting"
  burp_kv "owned rule name" "$rule_name"
  burp_kv "owned rule display name" "$rule_display_name"
  burp_kv "rule LocalAddress" "${act_gw:-?}"
  burp_kv "rule InterfaceAlias" "${interface_alias:-Any}"
  burp_kv "rule EnforcementStatus" "${enforcement:-unknown}"
  burp_kv "firewall decision" "$rule_decision"
  burp_kv "classification" "$classification"
  if [[ -n "${mismatches:-}" ]]; then
    burp_kv "rule mismatches" "$mismatches"
  elif [[ "$rule_decision" == "stale" && "${#BURP_FIREWALL_MISMATCHES[@]}" -gt 0 ]]; then
    burp_kv "rule mismatches" "${BURP_FIREWALL_MISMATCHES[*]}"
  fi
  if [[ -n "${legacy_host:-}${legacy_hyperv:-}" ]]; then
    burp_kv "legacy rules to remove" "${legacy_host:-} ${legacy_hyperv:-}"
  fi

  printf '\n'
  burp_info "PowerShell checks (Windows)"
  cat <<EOF

  Get-NetFirewallRule -Name '${rule_name}' | Select-Object Name,DisplayName,Enabled,Direction,Action
  Get-NetFirewallRule -Name '${rule_name}' | Get-NetFirewallAddressFilter
  Get-NetFirewallRule -Name '${rule_name}' | Get-NetFirewallPortFilter

EOF

  case "$classification" in
    no_listener)
      burp_err "No Windows listener on TCP ${port}"
      burp_kv "fix" "Start Burp Suite on Windows and enable the MCP extension"
      burp_print_burp_mcp_server_guide "$port"
      ;;
    loopback_only)
      burp_err "Burp is listening only on Windows loopback (127.0.0.1)"
      burp_kv "need" "MCP host 0.0.0.0 (or gateway ${gateway}) for WSL NAT"
      burp_print_burp_mcp_server_guide "$port"
      ;;
    hyperv_outbound_block)
      burp_err "WSL Hyper-V outbound policy appears to block traffic to the Windows host"
      burp_kv "fix" "Inspect Get-NetFirewallHyperVVMSetting — do not broadly flip defaults"
      ;;
    firewall_missing|firewall_stale|firewall_disabled)
      if [[ "$mode" == "mirrored" ]]; then
        burp_info "Mirrored mode: NAT firewall rule usually unnecessary — prefer 127.0.0.1:${port}"
      else
        burp_err "Windows Firewall likely blocking WSL → Burp MCP (owned rule ${rule_decision})"
        burp_kv "expected" "LocalAddress=Any RemoteAddress=${subnet} LocalPort=${port}"
        burp_kv "repair" "./scripts/setup/wsl/mcp-firewall.sh --apply --elevate"
      fi
      ;;
    ok)
      burp_ok "Windows listener + owned firewall rule look correct for NAT MCP"
      ;;
    *)
      burp_warn "Listener + firewall rule look plausible but TCP still failed"
      burp_kv "next" "Re-run ./scripts/setup/wsl/mcp-firewall.sh --diagnose; confirm Burp host is 0.0.0.0"
      burp_print_burp_mcp_server_guide "$port"
      ;;
  esac
  return 0
}
