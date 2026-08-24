#!/usr/bin/env bash
# Detect machine-local MCP settings; write or verify config/local.env.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"
# shellcheck source=../lib/help.sh
source "$SCRIPT_DIR/../lib/help.sh"

usage() {
  cat <<'EOF'
env.sh — detect / write / verify machine-local MCP env

Usage:
  ./scripts/setup/env.sh [options]

Default (no flags): print detected machine + MCP settings (no write).

Options:
  --write           Create/update config/local.env with detected host + port
  --dry-run         Show what --write would change (no file writes)
  --check           Verify local.env + reachability (TCP to Burp MCP)
  --fix-firewall   WSL NAT: diagnose + offer scoped Windows Firewall repair
  --force           With --write: overwrite existing BURP_MCP_* host/port keys
  -y, --yes         Non-interactive --write / --fix-firewall confirm skip
                    (firewall apply still requires --fix-firewall; may UAC)
  -h, --help        This help

Managed keys (written by --write):
  BURP_MCP_WINDOWS_HOST   TCP connect host (name kept for compatibility)
  BURP_MCP_PORT           MCP port (default 9876)

Host meaning by platform:
  wsl      — probe 127.0.0.1 then WSL gateway; mirrored prefers localhost offline
  macos/linux/windows — usually 127.0.0.1 (Burp on this host)

HTTP Host/Origin always stay 127.0.0.1:$PORT (see burp_export_mcp_connect_env).
Does not set BURP_MCP_PYTHON (prefer repo .venv via python.sh).
Does not pin a hunt — policy comes from cwd under projects/<target>/.
Does not modify .wslconfig.

Examples:
  ./scripts/setup/env.sh
  ./scripts/setup/env.sh --write -y
  ./scripts/setup/env.sh --check
  ./scripts/setup/env.sh --fix-firewall
  ./scripts/setup/env.sh --dry-run --write
EOF
}

DO_WRITE=0
DRY_RUN=0
DO_CHECK=0
DO_FIX_FIREWALL=0
FORCE=0
ASSUME_YES=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help|help) usage; exit 0 ;;
    --write) DO_WRITE=1 ;;
    --dry-run) DRY_RUN=1 ;;
    --check) DO_CHECK=1 ;;
    --fix-firewall) DO_FIX_FIREWALL=1 ;;
    --force) FORCE=1 ;;
    -y|--yes) ASSUME_YES=1 ;;
    *) burp_err "Unknown option: $1"; usage >&2; exit 1 ;;
  esac
  shift
done

ROOT="$(burp_repo_root)"
LOCAL_ENV="$(burp_local_env_path)"
EXAMPLE="$ROOT/config/local.env.example"
DEFAULT_PORT=9876

# Load existing local.env into the shell
burp_load_local_env

DETECTED_GATEWAY="$(burp_detect_gateway_ip || true)"
DETECTED_SUBNET="$(burp_detect_wsl_subnet || true)"
HOST_PLAT="$(burp_host_platform)"
NET_MODE="unknown"
if [[ "$HOST_PLAT" == "wsl" ]]; then
  NET_MODE="$(burp_wsl_networking_mode 2>/dev/null || echo unknown)"
fi
MIRRORED=0
[[ "$NET_MODE" == "mirrored" ]] && MIRRORED=1

# Probe without permanently mutating caller's exported host (use a subshell env copy).
PROBED_HOST=""
PROBED_PORT="$(burp_detect_mcp_port)"
if PROBED_HOST="$(burp_detect_windows_host 2>/dev/null)"; then
  :
else
  PROBED_HOST=""
fi

EFFECTIVE_HOST="${PROBED_HOST:-${BURP_MCP_WINDOWS_HOST:-$DETECTED_GATEWAY}}"
EFFECTIVE_PORT="${BURP_MCP_PORT:-$DEFAULT_PORT}"

print_inventory() {
  local mode="localhost"
  case "$HOST_PLAT" in
    wsl)
      case "$NET_MODE" in
        mirrored) mode="mirrored (prefer 127.0.0.1 when reachable)" ;;
        conflict) mode="ambiguous .wslconfig (probe-first; NAT-like fallback)" ;;
        unknown) mode="WSL (mode unknown; probe-first)" ;;
        *) mode="NAT (connect via WSL gateway when localhost unreachable)" ;;
      esac
      ;;
    macos|linux|windows) mode="same-host (127.0.0.1)" ;;
  esac
  burp_info "Machine inventory"
  burp_kv "user" "${USER:-?}"
  burp_kv "home" "${HOME:-?}"
  burp_kv "repo" "$ROOT"
  burp_kv "host platform" "$HOST_PLAT"
  burp_kv "MCP networking" "$mode"
  if [[ "$HOST_PLAT" == "wsl" ]]; then
    burp_kv "wslconfig mode" "$NET_MODE"
    burp_kv "WSL gateway" "${DETECTED_GATEWAY:-"(not detected)"}"
    burp_kv "WSL NAT subnet" "${DETECTED_SUBNET:-"(not detected)"}"
    burp_kv "HTTP Host header" "127.0.0.1:${EFFECTIVE_PORT}"
  fi
  burp_kv "probed MCP host" "${PROBED_HOST:-"(none)"}"
  burp_kv "BURP_MCP_WINDOWS_HOST" "${BURP_MCP_WINDOWS_HOST:-"(unset)"}"
  burp_kv "effective host" "${EFFECTIVE_HOST:-"(none)"}"
  burp_kv "BURP_MCP_PORT" "${BURP_MCP_PORT:-"(unset → $DEFAULT_PORT)"}"
  burp_kv "effective port" "$EFFECTIVE_PORT"
  burp_kv "local.env" "$([[ -f "$LOCAL_ENV" ]] && echo "$LOCAL_ENV" || echo "(missing)")"
  if PY="$(burp_resolve_python 2>/dev/null)"; then
    burp_kv "python" "$PY"
  else
    burp_kv "python" "(none — run python.sh)"
  fi
}

desired_host() {
  if [[ -n "${PROBED_HOST:-}" ]]; then
    printf '%s' "$PROBED_HOST"
  elif [[ -n "${BURP_MCP_WINDOWS_HOST:-}" ]]; then
    printf '%s' "$BURP_MCP_WINDOWS_HOST"
  elif [[ -n "${DETECTED_GATEWAY:-}" ]]; then
    printf '%s' "$DETECTED_GATEWAY"
  else
    return 1
  fi
}

desired_port() {
  printf '%s' "${BURP_MCP_PORT:-$DEFAULT_PORT}"
}

# Cached host in local.env is unreachable, but probe found a live host → replace without --force.
host_unreachable_cached() {
  local cached=$1 probed=$2 port=$3
  [[ -n "$cached" && -n "$probed" && "$cached" != "$probed" ]] || return 1
  burp_tcp_open "$cached" "$port" && return 1
  burp_tcp_open "$probed" "$port"
}

do_write() {
  local host port existing_host existing_port
  if ! host="$(desired_host)"; then
    burp_err "Cannot detect MCP host — set BURP_MCP_WINDOWS_HOST manually"
    return 1
  fi
  port="$(desired_port)"

  existing_host="$(burp_env_file_get "$LOCAL_ENV" BURP_MCP_WINDOWS_HOST)"
  existing_port="$(burp_env_file_get "$LOCAL_ENV" BURP_MCP_PORT)"

  burp_info "Planned local.env updates"
  printf '  BURP_MCP_WINDOWS_HOST=%s' "$host"
  if [[ -n "$existing_host" && "$existing_host" != "$host" ]]; then
    if [[ "$FORCE" -eq 1 ]]; then
      printf '  (was %s — --force overwrite)\n' "$existing_host"
    elif host_unreachable_cached "$existing_host" "$host" "$port"; then
      printf '  (was %s — unreachable; replacing with live probe)\n' "$existing_host"
    else
      printf '  (keep existing %s — pass --force to replace)\n' "$existing_host"
      host="$existing_host"
    fi
  else
    printf '\n'
  fi
  printf '  BURP_MCP_PORT=%s' "$port"
  if [[ -n "$existing_port" && "$existing_port" != "$port" ]]; then
    if [[ "$FORCE" -eq 1 ]]; then
      printf '  (was %s — --force overwrite)\n' "$existing_port"
    else
      printf '  (keep existing %s — pass --force to replace)\n' "$existing_port"
      port="$existing_port"
    fi
  else
    printf '\n'
  fi

  if [[ "$DRY_RUN" -eq 1 ]]; then
    burp_info "[dry-run] no files written"
    return 0
  fi

  if [[ "$ASSUME_YES" -ne 1 ]]; then
    if [[ -t 0 ]]; then
      if ! burp_confirm "Write $LOCAL_ENV"; then
        burp_info "Aborted"
        return 0
      fi
    else
      burp_err "No TTY — pass -y for non-interactive write"
      return 1
    fi
  fi

  mkdir -p "$(dirname "$LOCAL_ENV")"
  if [[ ! -f "$LOCAL_ENV" ]]; then
    if [[ -f "$EXAMPLE" ]]; then
      cp "$EXAMPLE" "$LOCAL_ENV"
      burp_info "Seeded $LOCAL_ENV from local.env.example"
    else
      cat > "$LOCAL_ENV" <<'EOF'
# Machine-local overrides (gitignored) — generated by scripts/setup/env.sh
EOF
    fi
  fi

  burp_env_file_set "$LOCAL_ENV" BURP_MCP_WINDOWS_HOST "$host"
  burp_env_file_set "$LOCAL_ENV" BURP_MCP_PORT "$port"
  burp_ok "Wrote $LOCAL_ENV"
}

do_fix_firewall() {
  local fw_args=()
  if ! burp_require_wsl "firewall repair"; then
    return 0
  fi
  if [[ "$MIRRORED" -eq 1 ]]; then
    burp_info "WSL networking mode is mirrored — localhost connect is preferred; NAT firewall rule is optional"
    burp_kv "note" "Owned rule (if present) is left in place unless you still apply"
  fi

  burp_info "Diagnosing Windows firewall / listeners…"
  burp_diagnose_mcp_tcp_failure || true

  case "${BURP_MCP_DIAG_CLASS:-}" in
    ok)
      # Field-level "ok" can still hide a dead TCP path (e.g. InterfaceAlias NotApplicable).
      if [[ -n "${DETECTED_GATEWAY:-}" ]] && burp_tcp_open "$DETECTED_GATEWAY" "$EFFECTIVE_PORT" 2; then
        burp_ok "No firewall repair needed — owned rule looks correct and TCP is open"
        if [[ "$MIRRORED" -eq 1 ]]; then
          burp_info "Mirrored mode does not require this NAT rule; leaving it in place is fine"
        fi
        return 0
      fi
      if [[ "$MIRRORED" -eq 1 ]]; then
        burp_warn "TCP ${DETECTED_GATEWAY:-?}:${EFFECTIVE_PORT} closed in mirrored mode — prefer 127.0.0.1; check Burp is up"
        burp_print_burp_mcp_server_guide "${EFFECTIVE_PORT}"
        return 0
      fi
      burp_warn "Firewall fields look correct but TCP ${DETECTED_GATEWAY:-?}:${EFFECTIVE_PORT} is closed — recreating owned rule"
      ;;
    firewall_missing|firewall_stale|firewall_disabled)
      ;;
    no_listener)
      burp_warn "No firewall repair needed until Burp MCP is listening"
      burp_print_burp_mcp_server_guide "${EFFECTIVE_PORT}"
      return 0
      ;;
    loopback_only)
      burp_warn "Fix Burp MCP bind/listen (needs 0.0.0.0), not the firewall rule"
      burp_print_burp_mcp_server_guide "${EFFECTIVE_PORT}"
      return 0
      ;;
    hyperv_outbound_block)
      burp_warn "Hyper-V outbound is blocking — do not auto-broaden policy. Inspect manually"
      return 1
      ;;
    unsupported_platform)
      return 0
      ;;
    *)
      if [[ "$MIRRORED" -eq 1 ]]; then
        burp_info "No NAT firewall repair indicated (mirrored mode)"
        return 0
      fi
      if [[ -n "${DETECTED_GATEWAY:-}" ]] && ! burp_tcp_open "$DETECTED_GATEWAY" "$EFFECTIVE_PORT" 2; then
        burp_warn "TCP closed — will recreate owned firewall rule"
      else
        burp_warn "Diagnosis did not clearly indicate a missing/stale owned rule"
        if [[ -t 0 && "$ASSUME_YES" -ne 1 ]]; then
          if ! burp_confirm "Still run firewall apply/what-if helper"; then
            return 0
          fi
        else
          return 0
        fi
      fi
      ;;
  esac

  printf '\n'
  burp_warn "Windows Firewall may be blocking WSL → Burp MCP"
  burp_kv "expected allow" "RemoteAddress=${DETECTED_SUBNET:-?} LocalAddress=Any TCP ${EFFECTIVE_PORT}"
  burp_kv "owned rule" "$BURP_MCP_FIREWALL_RULE_NAME"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    burp_info "[dry-run] would invoke: ./scripts/setup/wsl/mcp-firewall.sh --whatif"
    "$SCRIPT_DIR/wsl/mcp-firewall.sh" --whatif || true
    return 0
  fi

  if [[ "$ASSUME_YES" -ne 1 ]]; then
    if [[ -t 0 ]]; then
      if ! burp_confirm "Create/update the scoped Burp MCP firewall rule"; then
        burp_info "Declined — manual repair:"
        burp_kv "command" "./scripts/setup/wsl/mcp-firewall.sh --apply --elevate"
        return 0
      fi
    else
      burp_err "No TTY — re-run with: ./scripts/setup/env.sh --fix-firewall -y"
      burp_kv "or" "./scripts/setup/wsl/mcp-firewall.sh --apply --elevate -y"
      return 1
    fi
  fi

  fw_args=(--apply --elevate)
  [[ "$ASSUME_YES" -eq 1 ]] && fw_args+=(-y)
  "$SCRIPT_DIR/wsl/mcp-firewall.sh" "${fw_args[@]}"
}

do_check() {
  local fail=0 warn=0
  local host port cached_host tcp_closed=0 firewall_issue=0

  burp_info "env check"
  print_inventory
  echo

  if [[ ! -f "$LOCAL_ENV" ]]; then
    burp_warn "config/local.env missing — run: ./scripts/setup/env.sh --write -y"
    warn=$((warn + 1))
  else
    burp_ok "local.env present"
  fi

  # Fresh probe + exports for TCP check
  if burp_export_mcp_connect_env 2>/dev/null; then
    host="$BURP_MCP_WINDOWS_HOST"
    port="$BURP_MCP_PORT"
  else
    host="${PROBED_HOST:-${BURP_MCP_WINDOWS_HOST:-$DETECTED_GATEWAY}}"
    port="${BURP_MCP_PORT:-$DEFAULT_PORT}"
  fi

  if [[ -z "$host" ]]; then
    burp_err "No Windows host — set BURP_MCP_WINDOWS_HOST or run from WSL2"
    fail=$((fail + 1))
  else
    burp_ok "Host (TCP connect): $host"
    cached_host="$(burp_env_file_get "$LOCAL_ENV" BURP_MCP_WINDOWS_HOST)"
    if [[ -n "$cached_host" && -n "$PROBED_HOST" && "$cached_host" != "$PROBED_HOST" ]]; then
      burp_warn "local.env host ($cached_host) ≠ probed ($PROBED_HOST) — re-run --write -y (unreachable cache is replaced without --force)"
      warn=$((warn + 1))
    fi
  fi

  if [[ ! "$port" =~ ^[0-9]+$ ]] || [[ "$port" -lt 1 || "$port" -gt 65535 ]]; then
    burp_err "Invalid BURP_MCP_PORT: $port"
    fail=$((fail + 1))
  else
    burp_ok "Port: $port  (HTTP Host/Origin: 127.0.0.1:${port})"
  fi

  if PY="$(burp_resolve_python 2>/dev/null)"; then
    if "$PY" -c "import mcp, yaml, httpx" 2>/dev/null; then
      burp_ok "Python + MCP deps: $PY"
    else
      burp_warn "Python found but MCP deps incomplete: $PY — run ./scripts/setup/python.sh"
      warn=$((warn + 1))
    fi
  else
    burp_err "No Python — run ./scripts/setup/python.sh"
    fail=$((fail + 1))
  fi

  if [[ -n "$host" ]]; then
    if burp_tcp_open "$host" "$port"; then
      burp_ok "TCP ${host}:${port} open"
    else
      tcp_closed=1
      warn=$((warn + 1))
      if [[ "$HOST_PLAT" == "wsl" ]]; then
        burp_warn "TCP ${host}:${port} closed — diagnosing Windows side…"
        burp_diagnose_mcp_tcp_failure || true
        case "${BURP_MCP_DIAG_CLASS:-}" in
          firewall_missing|firewall_stale|firewall_disabled)
            firewall_issue=1
            burp_warn "Firewall repair: ./scripts/setup/env.sh --fix-firewall"
            ;;
          no_listener)
            burp_warn "Burp/MCP does not appear to be listening — start Burp with MCP enabled"
            burp_print_burp_mcp_server_guide "$port"
            ;;
          loopback_only)
            burp_warn "NAT bind issue — set Burp MCP host to 0.0.0.0 (disable extension first to edit)"
            burp_print_burp_mcp_server_guide "$port"
            ;;
          hyperv_outbound_block)
            burp_warn "Hyper-V outbound policy is blocking WSL → Windows host traffic"
            ;;
          ok|ok_investigate)
            burp_warn "Windows side looks configured; TCP still closed — check WSL/HNS or Burp host"
            burp_print_burp_mcp_server_guide "$port"
            ;;
          *)
            burp_warn "TCP closed — see diagnosis above (may be Burp stopped or network-state)"
            ;;
        esac
      else
        burp_warn "TCP ${host}:${port} closed — start Burp with MCP enabled"
      fi
    fi
  fi

  echo
  burp_info "Burp MCP checklist"
  case "$HOST_PLAT" in
    wsl)
      printf '  1. Run Burp Suite on Windows with the MCP extension enabled\n'
      printf '  2. Set MCP server host to 0.0.0.0 (disable extension before editing Advanced → Server)\n'
      if [[ "$MIRRORED" -eq 1 ]]; then
        printf '  3. Mirrored mode: WSL TCP connect target is usually 127.0.0.1:%s when reachable\n' "$port"
      else
        printf '  3. NAT mode: WSL TCP connect target is the Windows gateway (%s), port %s\n' \
          "${DETECTED_GATEWAY:-"<detect>"}" "$port"
        printf '     If TCP fails with a listener on 0.0.0.0, repair: ./scripts/setup/env.sh --fix-firewall\n'
      fi
      printf '  4. Auto-approve in-scope target hostnames in Burp\n'
      printf '  5. From this repo: ./scripts/check.sh && ./scripts/test.sh\n'
      printf '  6. Reload MCP in the IDE (Cursor: Settings → Tools & MCP)\n'
      ;;
    *)
      printf '  1. Run Burp Suite on this host with MCP enabled\n'
      printf '  2. MCP listen: 127.0.0.1:%s (or 0.0.0.0:%s)\n' "$port" "$port"
      printf '  3. Auto-approve in-scope target hostnames in Burp\n'
      printf '  4. From this repo: ./scripts/check.sh && ./scripts/test.sh\n'
      printf '  5. Reload MCP in the IDE (Cursor: Settings → Tools & MCP)\n'
      ;;
  esac

  echo
  if [[ "$fail" -gt 0 ]]; then
    burp_err "Check failed: $fail error(s), $warn warning(s)"
    return 1
  fi
  if [[ "$warn" -gt 0 ]]; then
    if [[ "$firewall_issue" -eq 1 ]]; then
      burp_warn "Check OK with $warn warning(s) — Windows Firewall rule missing/stale (not merely Burp stopped)"
    elif [[ "$tcp_closed" -eq 1 && "${BURP_MCP_DIAG_CLASS:-}" == "no_listener" ]]; then
      burp_warn "Check OK with $warn warning(s) — Burp may just be stopped"
    elif [[ "$tcp_closed" -eq 1 ]]; then
      burp_warn "Check OK with $warn warning(s) — see TCP diagnosis above"
    else
      burp_warn "Check OK with $warn warning(s)"
    fi
    return 0
  fi
  burp_ok "Check passed"
  return 0
}

# --- main ---
if [[ "$DO_CHECK" -eq 1 && "$DO_WRITE" -eq 1 ]]; then
  burp_err "Use --write and --check separately (write first, then check)"
  exit 1
fi

if [[ "$DO_FIX_FIREWALL" -eq 1 ]]; then
  print_inventory
  echo
  do_fix_firewall
  exit $?
fi

if [[ "$DO_WRITE" -eq 1 ]]; then
  print_inventory
  echo
  do_write
  exit $?
fi

if [[ "$DO_CHECK" -eq 1 ]]; then
  do_check
  exit $?
fi

# Default: inventory only
print_inventory
if [[ "$DRY_RUN" -eq 1 ]]; then
  burp_info "--dry-run with no --write: nothing to simulate (pass --write --dry-run)"
fi
burp_info "Next: ./scripts/setup/env.sh --write -y   or   --check"
