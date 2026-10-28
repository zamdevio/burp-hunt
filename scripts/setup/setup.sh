#!/usr/bin/env bash
# First-time repo bootstrap: env detect, Python, optional MCP registration.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"
# shellcheck source=../lib/help.sh
source "$SCRIPT_DIR/../lib/help.sh"

usage() {
  cat <<'EOF'
setup.sh — first-time repo bootstrap

Usage:
  ./scripts/setup/setup.sh [options]

Runs:
  1. ./scripts/setup/env.sh --write   (detect WSL host/port → config/local.env)
  2. ./scripts/setup/python.sh        (smart .venv / BURP_MCP_PYTHON check)
  3. optionally ./scripts/setup/mcp.sh
  4. optionally ./scripts/setup/burp/main.sh (Windows runners + desktop shortcut)
  5. ./scripts/setup/env.sh --check   (verify; TCP warn OK if Burp is stopped)

Options:
  --force           Pass --force to env/python/burp (rebuild .venv; overwrite)
  --yes, -y         Non-interactive defaults; skip MCP/burp prompts (use with --mcp/--burp)
  --mcp             Register MCP after python (interactive unless --all)
  --all             With --mcp: register all detected IDE/CLI targets
  --burp            Run burp/main.sh after MCP (staged jar and/or jar in BURP_HOME)
  --fix-firewall   After env check: repair scoped Windows Firewall rule (WSL NAT; may UAC)
  --skip-env        Skip env.sh write/check
  --skip-mcp        Never prompt for MCP registration
  --skip-burp       Never run burp/main.sh
  -h, --help        This help

Security: firewall mutation requires --fix-firewall (never implied by -y alone).

Examples:
  ./scripts/setup/setup.sh
  ./scripts/setup/setup.sh --yes --mcp --all
  ./scripts/setup/setup.sh --yes --burp
  ./scripts/setup/setup.sh --fix-firewall
  ./scripts/setup/setup.sh --force --skip-mcp
EOF
}

FORCE=0
ASSUME_YES=0
WANT_MCP=0
WANT_BURP=0
WANT_FIX_FIREWALL=0
SKIP_MCP=0
SKIP_ENV=0
SKIP_BURP=0
MCP_ALL=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help|help) usage; exit 0 ;;
    --force) FORCE=1 ;;
    --yes|-y) ASSUME_YES=1 ;;
    --mcp) WANT_MCP=1 ;;
    --burp) WANT_BURP=1 ;;
    --fix-firewall) WANT_FIX_FIREWALL=1 ;;
    --skip-mcp) SKIP_MCP=1 ;;
    --skip-env) SKIP_ENV=1 ;;
    --skip-burp) SKIP_BURP=1 ;;
    --all) MCP_ALL=1; WANT_MCP=1 ;;
    *) burp_err "Unknown option: $1"; usage >&2; exit 1 ;;
  esac
  shift
done

burp_info "Repo: $(burp_repo_root)"

if [[ "$SKIP_ENV" -eq 0 ]]; then
  ENV_ARGS=(--write)
  [[ "$ASSUME_YES" -eq 1 ]] && ENV_ARGS+=(-y)
  [[ "$FORCE" -eq 1 ]] && ENV_ARGS+=(--force)
  if [[ "$ASSUME_YES" -eq 1 || -t 0 ]]; then
    "$SCRIPT_DIR/env.sh" "${ENV_ARGS[@]}"
  else
    burp_info "Non-interactive without -y — env write skipped (pass -y or run env.sh --write -y)"
  fi
else
  burp_info "Skipped env (--skip-env)"
fi

PY_ARGS=()
[[ "$FORCE" -eq 1 ]] && PY_ARGS+=(--force)
[[ "$ASSUME_YES" -eq 1 ]] && PY_ARGS+=(--yes)

"$SCRIPT_DIR/python.sh" "${PY_ARGS[@]+"${PY_ARGS[@]}"}"

if [[ "$SKIP_MCP" -eq 1 ]]; then
  burp_info "Skipped MCP registration (--skip-mcp)"
else
  run_mcp=0
  if [[ "$WANT_MCP" -eq 1 ]]; then
    run_mcp=1
  elif [[ "$ASSUME_YES" -eq 1 ]]; then
    burp_info "Non-interactive — skip MCP (pass --mcp --all to register)"
  elif [[ -t 0 ]]; then
    if burp_confirm "Register Burp MCP in IDE/CLI configs now?"; then
      run_mcp=1
    fi
  else
    burp_info "Non-interactive — run ./scripts/setup/mcp.sh --help later"
  fi

  if [[ "$run_mcp" -eq 1 ]]; then
    MCP_ARGS=()
    [[ "$MCP_ALL" -eq 1 ]] && MCP_ARGS+=(--all)
    [[ "$ASSUME_YES" -eq 1 ]] && MCP_ARGS+=(-y)
    "$SCRIPT_DIR/mcp.sh" "${MCP_ARGS[@]+"${MCP_ARGS[@]}"}"
  elif [[ "$WANT_MCP" -ne 1 && "$ASSUME_YES" -ne 1 ]]; then
    burp_info "Skip — run ./scripts/setup/mcp.sh --help later"
  fi
fi

if [[ "$SKIP_BURP" -eq 1 ]]; then
  burp_info "Skipped burp/main.sh (--skip-burp)"
else
  run_burp=0
  if [[ "$WANT_BURP" -eq 1 ]]; then
    run_burp=1
  elif [[ "$ASSUME_YES" -eq 1 ]]; then
    burp_info "Non-interactive — skip burp (pass --burp to wire Windows runners)"
  elif [[ -t 0 ]]; then
    if burp_confirm "Wire Windows Burp home (runners + desktop shortcut)?"; then
      run_burp=1
    fi
  fi

  if [[ "$run_burp" -eq 1 ]]; then
    BURP_ARGS=(-y)
    [[ "$FORCE" -eq 1 ]] && BURP_ARGS+=(--force)
    "$SCRIPT_DIR/burp/main.sh" "${BURP_ARGS[@]}" || burp_warn "burp failed — try: ./scripts/setup/burp/main.sh --fetch-jar -y && ./scripts/setup/burp/main.sh -y"
  fi
fi

if [[ "$SKIP_ENV" -eq 0 ]]; then
  echo
  # Non-fatal for setup if Burp is down — env.sh --check exits 0 on warnings
  "$SCRIPT_DIR/env.sh" --check || burp_warn "env --check reported errors — fix local.env / python, then re-run"

  # Optional NAT firewall repair. Mutation requires --fix-firewall or interactive confirm.
  # -y alone never mutates firewall. Non-WSL platforms skip cleanly.
  if [[ "$WANT_FIX_FIREWALL" -eq 1 ]]; then
    if burp_require_wsl "firewall repair"; then
      FW_ARGS=(--fix-firewall)
      [[ "$ASSUME_YES" -eq 1 ]] && FW_ARGS+=(-y)
      "$SCRIPT_DIR/env.sh" "${FW_ARGS[@]}" || burp_warn "firewall repair did not complete"
    fi
  elif burp_is_wsl && [[ "$ASSUME_YES" -ne 1 && -t 0 ]]; then
    gw="$(burp_detect_gateway_ip || true)"
    port="$(burp_detect_mcp_port)"
    if [[ -n "$gw" ]] && ! burp_tcp_open "$gw" "$port" 2; then
      burp_info "WSL cannot reach gateway ${gw}:${port} — read-only diagnosis…"
      burp_diagnose_mcp_tcp_failure || true
      case "${BURP_MCP_DIAG_CLASS:-}" in
        firewall_missing|firewall_stale|firewall_disabled)
          printf '\n'
          burp_warn "Windows Firewall appears to block WSL → Burp MCP (scoped rule missing/stale)"
          if burp_confirm "Create/update the scoped Burp MCP firewall rule now"; then
            "$SCRIPT_DIR/env.sh" --fix-firewall || burp_warn "firewall repair did not complete"
          else
            burp_info "Skipped — later: ./scripts/setup/env.sh --fix-firewall"
            burp_kv "or" "./scripts/setup/wsl/mcp-firewall.sh --apply --elevate"
          fi
          ;;
        loopback_only|no_listener)
          burp_print_burp_mcp_server_guide "$port"
          ;;
      esac
    fi
  fi
fi

# Major version from a java/javac binary (setup.sh-local; burp java helpers live
# in the burp modules, not sourced here).
_shell_java_major() {
  local bin=$1 line
  [[ -n "${bin:-}" && -x "${bin:-}" ]] || return 1
  line="$("$bin" -version 2>&1 | head -n1)" || return 1
  if [[ "$line" =~ version\ \"1\.([0-9]+) ]]; then
    printf '%s' "${BASH_REMATCH[1]}"
  elif [[ "$line" =~ version\ \"([0-9]+) ]]; then
    printf '%s' "${BASH_REMATCH[1]}"
  elif [[ "$line" =~ ^javac[[:space:]]+([0-9]+) ]]; then
    printf '%s' "${BASH_REMATCH[1]}"
  else
    return 1
  fi
}

# Final "what to do next" — per platform, with the actual resolved paths
# (BURP_HOME, launcher, jar/loader, java, MCP host/port, python).
print_final_summary() {
  local plat root home home_fs home_disp java_bin javac_bin jmaj jcmaj
  local jar_name launcher loader mcp_host mcp_port py
  local -a jars=()
  plat="$(burp_host_platform)"
  root="$(burp_repo_root)"
  burp_load_local_env

  home="${BURP_HOME:-}"
  if [[ -z "$home" ]]; then
    if [[ "$plat" == "wsl" || "$plat" == "windows" ]]; then
      home="${USERPROFILE:-C:/Users/you}\\BurpSuite"
    else
      home="${HOME}/BurpSuite"
    fi
  fi
  home_fs="$home"
  if [[ "$plat" == "wsl" && "$home" =~ ^([A-Za-z]):/(.*)$ ]]; then
    home_fs="/mnt/${BASH_REMATCH[1],,}/${BASH_REMATCH[2]}"
  fi
  home_disp="$home"
  if [[ "$home" =~ ^[A-Za-z]: ]]; then
    home_disp="${home//\//\\}"
  fi

  shopt -s nullglob
  jars=("$home_fs"/burpsuite*.jar)
  shopt -u nullglob
  [[ ${#jars[@]} -gt 0 ]] && jar_name="$(basename "${jars[0]}")"
  [[ -f "$home_fs/burploader.jar" ]] && loader="present"
  [[ -f "$home_fs/burpsuite.sh" || -f "$home_fs/burpsuite.bat" ]] && launcher="present"

  # Shell environment java (what the launchers auto-detect at runtime)
  java_bin="$(command -v java 2>/dev/null || true)"
  javac_bin="$(command -v javac 2>/dev/null || true)"
  jmaj="$(_shell_java_major "$java_bin" 2>/dev/null || true)"
  jcmaj="$(_shell_java_major "$javac_bin" 2>/dev/null || true)"

  mcp_host="${BURP_MCP_WINDOWS_HOST:-127.0.0.1}"
  mcp_port="${BURP_MCP_PORT:-9876}"
  py="$(burp_resolve_python 2>/dev/null || true)"
  [[ -n "$py" ]] || py="${BURP_MCP_PYTHON:-$root/.venv/bin/python}"

  echo
  echo "──────────────────────────────────────────────────────────────"
  burp_ok "Setup finished"
  burp_info "What to do next (platform: $plat)"
  echo
  echo "  Runtime dir (BURP_HOME)  ${home_disp}"
  echo "  Jar                      ${jar_name:-(none)}"
  echo "  Loader (burploader.jar)  ${loader:-missing}"
  echo "  Launcher                 ${launcher:+present}"
  if ! burp_burp_on_windows; then
    echo "  Java util (java/javac)   ${java_bin:-not found} / ${javac_bin:-not found}"
  fi
  echo

  printf '  Java shell version: '
  if [[ -n "$jmaj" ]]; then
    printf 'java major %s, ' "$jmaj"
  else
    printf 'java not found, '
  fi
  if [[ -n "$jcmaj" ]]; then
    printf 'javac major %s' "$jcmaj"
  else
    printf 'javac not found'
  fi
  if [[ "$jcmaj" == "21" ]]; then
    printf '  → OK for loader build\n'
  elif [[ "$jcmaj" =~ ^(17|18|19|20)$ ]]; then
    printf '  → usable (JDK 21 recommended)\n'
  else
    printf '  → loader build needs JDK 17-21 (see setup/mise guidance) \n'
  fi
  echo

  if ! burp_burp_on_windows; then
    echo "  Run Burp on this host:"
    if [[ -x "$home_fs/burpsuite.sh" ]]; then
      printf '    cd %s && ./burpsuite.sh [--project-file|-p Projects/foo.burp]\n' "$home_fs"
      printf '    (optionally: ln -sf %s/burpsuite.sh ~/.local/bin/burp)\n' "$home_fs"
    else
      printf '    Not wired yet — run: ./scripts/setup/burp/main.sh -y\n'
    fi
  else
    echo "  Run Burp on Windows:"
    printf '    %sburpsuite.bat      (or desktop shortcut “%s”)\n' "$home_disp" "${SHORTCUT_NAME:-Burp Suite Professional}"
    if [[ "$plat" == "wsl" ]]; then
      printf '    Loader JAR is built inside WSL (javac) and copied to %sburploader.jar\n' "$home_disp"
    fi
  fi
  echo

  printf '  MCP bridge: python %s\n' "${py:-(unknown)}"
  if burp_burp_on_windows && [[ "$plat" == "wsl" ]]; then
    echo "  Enable Burp MCP extension → Advanced → Server listen 0.0.0.0:$mcp_port"
    echo "  Target from WSL: host $mcp_host:$mcp_port (mirrored=127.0.0.1, NAT=WSL gateway)"
  else
    echo "  Enable Burp MCP extension → listen 127.0.0.1:$mcp_port"
  fi
  echo "  Then verify + smoke test:"
  printf '    %s/scripts/check.sh && %s/scripts/test.sh\n' "$root" "$root"
  echo
  echo "  Docs: ./scripts/help.sh"
  echo "──────────────────────────────────────────────────────────────"
}

echo
burp_ok "Setup finished"
print_final_summary
burp_info "Guide: ./scripts/help.sh"
burp_info "Next (Burp running on Windows with MCP): ./scripts/check.sh && ./scripts/test.sh"
