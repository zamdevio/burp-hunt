#!/usr/bin/env bash
# Platform-aware setup guide for this repo.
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
  burp_show_help "help.sh" "platform-aware guide for Burp MCP setup + daily use" \
"./scripts/help.sh [--next] [--burp] [--firewall] [--all]

  (default)   Detect this machine and print the right path
  --next      Short “run these next” command list only
  --burp      Burp MCP extension checklist (Windows UI steps)
  --firewall  WSL NAT firewall section only
  --all       Full guide (setup + Burp + verify + hunt tips)"
}

WANT_NEXT=0
WANT_BURP=0
WANT_FIREWALL=0
WANT_ALL=0

if burp_wants_help "$@"; then usage; exit 0; fi
while [[ $# -gt 0 ]]; do
  case "$1" in
    --next) WANT_NEXT=1 ;;
    --burp) WANT_BURP=1 ;;
    --firewall) WANT_FIREWALL=1 ;;
    --all) WANT_ALL=1 ;;
    *) burp_err "Unknown option: $1"; usage >&2; exit 1 ;;
  esac
  shift
done

# Default: inventory + platform path. --all expands sections.
if [[ "$WANT_NEXT$WANT_BURP$WANT_FIREWALL$WANT_ALL" == "0000" ]]; then
  : # default mode
fi

burp_load_local_env
PLAT="$(burp_host_platform)"
PORT="$(burp_detect_mcp_port)"
GATEWAY="$(burp_detect_gateway_ip 2>/dev/null || true)"
SUBNET="$(burp_detect_wsl_subnet 2>/dev/null || true)"
MODE="unknown"
PROBED=""
if [[ "$PLAT" == "wsl" ]]; then
  MODE="$(burp_wsl_networking_mode 2>/dev/null || echo unknown)"
fi
PROBED="$(burp_detect_windows_host 2>/dev/null || true)"
LOCAL_ENV="$(burp_local_env_path)"
PY="$(burp_resolve_python 2>/dev/null || true)"

print_header() {
  printf '\n\033[1;36m%s\033[0m\n' "$1"
}

print_inventory() {
  print_header "This machine"
  burp_kv "repo" "$ROOT"
  burp_kv "platform" "$PLAT"
  case "$PLAT" in
    wsl)
      burp_kv "WSL networking" "$MODE"
      burp_kv "WSL gateway" "${GATEWAY:-(undetected)}"
      burp_kv "WSL NAT subnet" "${SUBNET:-(undetected)}"
      ;;
  esac
  burp_kv "probed MCP host" "${PROBED:-(none — is Burp up?)}"
  burp_kv "MCP port" "$PORT"
  burp_kv "HTTP Host/Origin" "127.0.0.1:${PORT} (always)"
  burp_kv "local.env" "$([[ -f "$LOCAL_ENV" ]] && echo "$LOCAL_ENV" || echo "(missing — run env.sh --write)")"
  burp_kv "python" "${PY:-(none — run setup/python.sh)}"
}

print_burp_checklist() {
  print_header "Burp on Windows (you do this in the UI)"
  cat <<EOF
  Scripts cannot flip Burp’s MCP settings. Do this once (and when it breaks):

  1. Install the PortSwigger MCP extension (BApp Store) if missing.
  2. Enable the MCP extension.
  3. Advanced → Server: set host to 0.0.0.0 and port ${PORT}.
     - NAT WSL needs 0.0.0.0 so Linux can reach the Windows gateway.
     - Mirrored WSL often works with 127.0.0.1, but 0.0.0.0 works for both.
  4. To edit Advanced → Server later:
       disable the MCP extension → change host/port → re-enable.
     Editing while enabled can fail silently.
  5. Auto-approve in-scope target hostnames in Burp before sending traffic.
EOF
}

print_firewall_section() {
  print_header "WSL NAT firewall (scripts own this)"
  cat <<EOF
  One owned Windows rule: BurpSuite-MCP-WSL
    LocalAddress=Any, RemoteAddress=<WSL subnet>, LocalPort=${PORT}

  Diagnose / repair (may prompt UAC — click Yes):

    ./scripts/setup/wsl/mcp-firewall.sh --diagnose
    ./scripts/setup/env.sh --fix-firewall -y

  Or apply directly:

    ./scripts/setup/wsl/mcp-firewall.sh --apply --elevate -y

  Mirrored mode usually does not need this rule (prefer 127.0.0.1:${PORT}).
EOF
}

print_next_commands() {
  print_header "Run these next"
  case "$PLAT" in
    wsl)
      cat <<EOF
  # First-time / fresh machine
  ./scripts/setup/setup.sh -y --mcp --all
  # or step-by-step:
  ./scripts/setup/python.sh
  ./scripts/setup/env.sh --write -y
  ./scripts/setup/env.sh --fix-firewall -y    # NAT only when TCP fails; UAC
  ./scripts/setup/mcp.sh --all -y             # Cursor / other IDEs

  # Prove MCP works (Burp running + MCP enabled + 0.0.0.0)
  ./scripts/check.sh && ./scripts/test.sh

  # Daily after reboot
  ./scripts/setup/env.sh --write -y
  ./scripts/check.sh
EOF
      if [[ "$MODE" == "nat" ]]; then
        printf '\n  # If check.sh fails TCP on NAT:\n'
        printf '  ./scripts/setup/env.sh --fix-firewall -y\n'
      fi
      ;;
    windows)
      cat <<EOF
  ./scripts/setup/python.sh
  ./scripts/setup/env.sh --write -y
  ./scripts/setup/mcp.sh --all -y
  ./scripts/check.sh && ./scripts/test.sh
  # Burp MCP can stay on 127.0.0.1 when Burp is on this same Windows host.
EOF
      ;;
    macos|linux)
      cat <<EOF
  ./scripts/setup/python.sh
  ./scripts/setup/env.sh --write -y
  ./scripts/setup/mcp.sh --all -y
  ./scripts/check.sh && ./scripts/test.sh
  # Burp must run on this machine (localhost). No WSL firewall helpers.
EOF
      ;;
    *)
      cat <<EOF
  ./scripts/setup/python.sh
  ./scripts/setup/env.sh --write -y
  ./scripts/check.sh
EOF
      ;;
  esac
}

print_platform_story() {
  print_header "How connect works on ${PLAT}"
  case "$PLAT" in
    wsl)
      cat <<EOF
  Cursor (WSL) → core/mcp.sh → TCP to Windows Burp MCP → SSE bridge

  Connect host (probed):
    mirrored → prefer 127.0.0.1:${PORT} when open
    nat      → prefer gateway ${GATEWAY:-<detect>}:${PORT} when localhost closed

  HTTP Host / Origin stay 127.0.0.1:${PORT} (Burp requires that).
  Firewall: only classic NAT usually needs BurpSuite-MCP-WSL (scripts apply it).
EOF
      ;;
    windows|macos|linux)
      cat <<EOF
  Cursor → core/mcp.sh → TCP 127.0.0.1:${PORT} → Burp on this host
  HTTP Host / Origin: 127.0.0.1:${PORT}
EOF
      ;;
    *)
      printf '  Unknown platform — run ./scripts/setup/env.sh for inventory.\n'
      ;;
  esac
}

print_verify_and_hunt() {
  print_header "Verify + hunt"
  cat <<EOF
  ./scripts/check.sh          # TCP + SSE smoke
  ./scripts/test.sh           # full MCP handshake + tools
  ./scripts/smoke.sh          # repo scripts (no Burp)
  ./scripts/verify-portable.sh

  Hunts live under projects/<target>/ — open that folder in Cursor for policy.
  Start: projects/README.md  then  projects/<target>/README.md
EOF
}

print_troubleshoot() {
  print_header "If it fails"
  case "$PLAT" in
    wsl)
      cat <<EOF
  TCP timeout to gateway
    → ./scripts/setup/env.sh --fix-firewall -y
    → confirm Burp MCP host is 0.0.0.0 (disable extension before editing)

  Listener only on 127.0.0.1
    → same Burp host fix (0.0.0.0)

  check/test pass but Cursor shows 0 tools
    → Settings → Tools & MCP → reload burp
    → ./scripts/setup/mcp.sh --all -y

  More: README.md  ·  maintainer/systems/core/bridge.md  ·  scripts/setup/wsl/README.md
EOF
      ;;
    *)
      cat <<EOF
  Start Burp with MCP enabled; ./scripts/setup/env.sh --check
  Reload MCP in the IDE after ./scripts/setup/mcp.sh
EOF
      ;;
  esac
}

# --- main ---
if [[ "$WANT_NEXT" -eq 1 && "$WANT_BURP$WANT_FIREWALL$WANT_ALL" == "000" ]]; then
  print_inventory
  print_next_commands
  exit 0
fi

print_inventory
print_platform_story

if [[ "$WANT_BURP" -eq 1 || "$WANT_ALL" -eq 1 || "$WANT_BURP$WANT_FIREWALL$WANT_ALL" == "000" ]]; then
  # Default + --all/--burp: always show Burp checklist (critical on WSL).
  if [[ "$PLAT" == "wsl" || "$PLAT" == "windows" || "$WANT_BURP" -eq 1 || "$WANT_ALL" -eq 1 ]]; then
    print_burp_checklist
  fi
fi

if [[ "$PLAT" == "wsl" && ( "$WANT_FIREWALL" -eq 1 || "$WANT_ALL" -eq 1 || "$WANT_BURP$WANT_FIREWALL$WANT_ALL" == "000" ) ]]; then
  if [[ "$MODE" != "mirrored" || "$WANT_FIREWALL" -eq 1 || "$WANT_ALL" -eq 1 ]]; then
    print_firewall_section
  else
    print_header "WSL firewall"
    printf '  Mirrored mode: NAT rule usually unnecessary. Prefer 127.0.0.1:%s\n' "$PORT"
    printf '  Optional: ./scripts/setup/wsl/mcp-firewall.sh --diagnose\n'
  fi
fi

print_next_commands

if [[ "$WANT_ALL" -eq 1 ]]; then
  print_verify_and_hunt
  print_troubleshoot
else
  print_header "More"
  printf '  Full guide:  ./scripts/help.sh --all\n'
  printf '  Burp only:   ./scripts/help.sh --burp\n'
  if [[ "$PLAT" == "wsl" ]]; then
    printf '  Firewall:    ./scripts/help.sh --firewall\n'
  fi
  printf '  Commands:    ./scripts/help.sh --next\n'
fi

echo
burp_ok "help.sh done — follow “Run these next” for this platform"
