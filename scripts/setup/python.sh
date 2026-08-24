#!/usr/bin/env bash
# Create or skip repo-local .venv based on existing Python + config/local.env.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"

usage() {
  cat <<'EOF'
python.sh — smart .venv setup for the Burp MCP bridge

Usage:
  ./scripts/setup/python.sh [--force] [--yes]

Checks system python3, existing .venv/, and config/local.env (BURP_MCP_PYTHON).
Creates a repo .venv only when nothing usable already has requirements.txt deps.

Options:
  --force     Always (re)create/update repo .venv and install requirements
  --yes, -y   Non-interactive defaults (skip optional .venv if override is good)
  -h, --help  Show this help

Bridge Python resolution (burp_resolve_python):
  1. BURP_MCP_PYTHON from config/local.env (if executable)
  2. .venv/bin/python  (or .venv/Scripts/python.exe on Windows)
  3. python3 / py -3 on PATH

Pure Windows: this script never silently installs system Python. It creates a
repo .venv only. If no Python 3.10+ is found, it prints install guidance
(optional confirmed winget). WSL/macOS/Linux use system python3 → .venv.

Do not set a hunt target in config/local.env.
Policy loads from projects/<name>/config/policy.yml via script --project-root
or MCP cwd under that project.
EOF
}

FORCE=0
ASSUME_YES=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help|help) usage; exit 0 ;;
    --force) FORCE=1 ;;
    --yes|-y) ASSUME_YES=1 ;;
    *) burp_err "Unknown option: $1"; usage >&2; exit 1 ;;
  esac
  shift
done

ROOT="$(burp_repo_root)"
REQ="$ROOT/requirements.txt"
VENV="$ROOT/.venv"
LOCAL_ENV="$ROOT/config/local.env"
HOST_PLAT="$(burp_host_platform)"

# Windows venv layout vs POSIX
if [[ "$HOST_PLAT" == "windows" ]]; then
  VENV_PY="$VENV/Scripts/python.exe"
else
  VENV_PY="$VENV/bin/python"
fi

if [[ ! -f "$REQ" ]]; then
  burp_err "Missing $REQ"
  exit 1
fi

burp_load_local_env

# Modules we care about for the MCP bridge (names as imported)
REQUIRED_IMPORTS=(mcp yaml httpx)

python_ok() {
  local py=$1
  [[ -n "$py" && -x "$py" ]] || return 1
  "$py" -c "import sys; raise SystemExit(0 if sys.version_info >= (3, 10) else 1)" 2>/dev/null
}

# Exit 0 if all REQUIRED_IMPORTS import cleanly
python_has_deps() {
  local py=$1 mod
  python_ok "$py" || return 1
  for mod in "${REQUIRED_IMPORTS[@]}"; do
    "$py" -c "import ${mod}" 2>/dev/null || return 1
  done
  return 0
}

python_version() {
  local py=$1
  "$py" -c 'import sys; print("%d.%d.%d" % sys.version_info[:3])' 2>/dev/null || echo "?"
}

describe_python() {
  local label=$1 py=$2
  if [[ -z "$py" || ! -x "$py" ]]; then
    printf '  %-18s %s\n' "$label" "(missing)"
    return
  fi
  local ver deps
  ver="$(python_version "$py")"
  if python_has_deps "$py"; then
    deps="deps=ok (mcp, yaml, httpx)"
  else
    deps="deps=incomplete"
  fi
  printf '  %-18s %s  (%s, %s)\n' "$label" "$py" "py${ver}" "$deps"
}

ask_yn() {
  local prompt=$1 default=${2:-n} ans
  if [[ "$ASSUME_YES" -eq 1 ]]; then
    [[ "$default" == "y" ]] && return 0 || return 1
  fi
  if [[ ! -t 0 ]]; then
    [[ "$default" == "y" ]] && return 0 || return 1
  fi
  if [[ "$default" == "y" ]]; then
    read -r -p "$prompt [Y/n] " ans || true
    case "${ans:-Y}" in n|N|no|No) return 1 ;; *) return 0 ;; esac
  else
    read -r -p "$prompt [y/N] " ans || true
    case "${ans:-N}" in y|Y|yes|Yes) return 0 ;; *) return 1 ;; esac
  fi
}

ensure_venv_deps() {
  burp_info "Installing requirements into $VENV"
  if ! "$VENV_PY" -m pip --version >/dev/null 2>&1; then
    burp_warn ".venv has no pip — bootstrapping ensurepip"
    "$VENV_PY" -m ensurepip --upgrade >/dev/null 2>&1 || true
  fi
  if ! "$VENV_PY" -m pip --version >/dev/null 2>&1; then
    burp_err "pip still missing in $VENV — recreate with: ./scripts/setup/python.sh --force"
    return 1
  fi
  "$VENV_PY" -m pip install -q -U pip
  "$VENV_PY" -m pip install -q -r "$REQ"
  burp_ok "Python ready: $VENV_PY ($(python_version "$VENV_PY"))"
}

create_venv() {
  if [[ -d "$VENV" ]]; then
    burp_warn "Removing unusable .venv at $VENV"
    rm -rf "$VENV"
  fi
  burp_info "Creating .venv at $VENV"
  "$SYS_PY" -m venv "$VENV"
  HAS_VENV=1
}

venv_has_pip() {
  [[ -x "$VENV_PY" ]] && "$VENV_PY" -m pip --version >/dev/null 2>&1
}

burp_print_python_guidance() {
  local plat
  plat="$(burp_host_platform)"
  burp_info "Python 3.10+ required for the MCP bridge (platform: $plat)"
  case "$plat" in
    windows)
      printf '  Install Python for Windows (user PATH + py launcher), then re-run this script.\n'
      printf '  Recommended: https://www.python.org/downloads/windows/\n'
      printf '    - Check "Add python.exe to PATH"\n'
      printf '    - Include the py launcher\n'
      printf '  Or winget (optional — only if you confirm):\n'
      printf '    winget install -e --id Python.Python.3.12\n'
      printf '  Then: py -3 --version && ./scripts/setup/python.sh\n'
      printf '  This script only creates repo .venv — it does not replace system Python.\n'
      ;;
    macos)
      printf '  brew install python@3.12\n'
      printf '  # or: https://www.python.org/downloads/macos/\n'
      ;;
    linux|wsl)
      printf '  sudo apt update && sudo apt install -y python3 python3-venv python3-pip\n'
      ;;
    *)
      printf '  Install Python 3.10+ and ensure python3 is on PATH.\n'
      ;;
  esac
}

# --- inventory ---
SYS_PY=""
if command -v python3 >/dev/null 2>&1; then
  SYS_PY="$(command -v python3)"
elif command -v python >/dev/null 2>&1; then
  # Windows / some installs ship "python" not "python3"
  SYS_PY="$(command -v python)"
elif command -v py >/dev/null 2>&1; then
  # Windows py launcher
  if py -3 -c "import sys" >/dev/null 2>&1; then
    SYS_PY="$(py -3 -c 'import sys; print(sys.executable)' 2>/dev/null | tr -d '\r')"
  fi
fi

if [[ -z "$SYS_PY" ]] || ! python_ok "$SYS_PY"; then
  if [[ -z "$SYS_PY" ]]; then
    burp_err "No usable Python 3.10+ on PATH"
  else
    burp_err "Python at $SYS_PY is older than 3.10 — need 3.10+"
  fi
  burp_print_python_guidance
  if [[ "$(burp_host_platform)" == "windows" ]] && command -v winget >/dev/null 2>&1; then
    if ask_yn "Install Python 3.12 via winget now? (does not remove other Pythons)" "n"; then
      burp_info "Running: winget install -e --id Python.Python.3.12"
      winget install -e --id Python.Python.3.12 || {
        burp_err "winget install failed — install from python.org and re-run"
        exit 1
      }
      burp_ok "winget finished — open a new terminal so PATH updates, then re-run ./scripts/setup/python.sh"
      exit 0
    fi
  fi
  exit 1
fi

OVERRIDE_PY="${BURP_MCP_PYTHON:-}"
[[ -n "$OVERRIDE_PY" && -x "$OVERRIDE_PY" ]] || OVERRIDE_PY=""

HAS_VENV=0
VENV_BROKEN=0
[[ -x "$VENV_PY" ]] && HAS_VENV=1

if [[ "$HAS_VENV" -eq 1 ]] && ! venv_has_pip; then
  VENV_BROKEN=1
  HAS_VENV=0
  burp_warn "Broken .venv detected (python present, pip missing) — will recreate only if needed"
fi

burp_info "Python inventory"
describe_python "system python3" "$SYS_PY"
if [[ "$HAS_VENV" -eq 1 ]]; then
  describe_python ".venv" "$VENV_PY"
elif [[ "$VENV_BROKEN" -eq 1 ]]; then
  printf '  %-18s %s\n' ".venv" "$VENV (broken — no pip)"
else
  describe_python ".venv" ""
fi
describe_python "local.env override" "$OVERRIDE_PY"

if [[ -f "$LOCAL_ENV" ]] && grep -qE '^[[:space:]]*BURP_PROJECT=' "$LOCAL_ENV" 2>/dev/null; then
  burp_warn "config/local.env has obsolete BURP_PROJECT= — remove that line (policy uses cwd under projects/<target>/)"
fi

# --- decisions ---
if [[ "$FORCE" -eq 1 ]]; then
  burp_info "--force: (re)building repo .venv"
  if [[ "$HAS_VENV" -eq 0 || "$VENV_BROKEN" -eq 1 || ! venv_has_pip ]]; then
    create_venv
  fi
  ensure_venv_deps
  if [[ -n "$OVERRIDE_PY" && "$OVERRIDE_PY" != "$VENV_PY" ]]; then
    burp_warn "local.env still points BURP_MCP_PYTHON at $OVERRIDE_PY"
    burp_warn "Bridge will use that override until you remove/comment it (or point it at .venv)."
  else
    burp_info "Bridge will prefer .venv unless BURP_MCP_PYTHON is set."
  fi
  exit 0
fi

# Already have a healthy repo venv
if [[ "$HAS_VENV" -eq 1 ]] && python_has_deps "$VENV_PY"; then
  burp_ok "Repo .venv already has required deps — refreshing install"
  ensure_venv_deps
  if [[ -n "$OVERRIDE_PY" && "$OVERRIDE_PY" != "$VENV_PY" ]]; then
    burp_warn "Note: BURP_MCP_PYTHON=$OVERRIDE_PY still wins over .venv for the MCP bridge."
  fi
  exit 0
fi

# Override already good — creating .venv is optional
if [[ -n "$OVERRIDE_PY" ]] && python_has_deps "$OVERRIDE_PY"; then
  burp_ok "BURP_MCP_PYTHON already usable: $OVERRIDE_PY"
  burp_info "Repo .venv is optional — MCP bridge will use the override."
  if ask_yn "Still create/update repo .venv as a portable fallback?" "n"; then
    [[ "$HAS_VENV" -eq 0 || "$VENV_BROKEN" -eq 1 || ! venv_has_pip ]] && create_venv
    ensure_venv_deps
  else
    # Leftover empty/incomplete .venv is confusing when override is the real interpreter
    if [[ -d "$VENV" ]] && ask_yn "Remove unused/incomplete .venv at $VENV?" "y"; then
      rm -rf "$VENV"
      burp_ok "Removed .venv"
    fi
    burp_ok "Skipped .venv — using $OVERRIDE_PY"
  fi
  exit 0
fi

# System python already good (unusual but possible)
if python_has_deps "$SYS_PY"; then
  burp_ok "System python3 already has required deps: $SYS_PY"
  if ask_yn "Create repo .venv anyway (recommended for isolation)?" "y"; then
    [[ "$HAS_VENV" -eq 0 || "$VENV_BROKEN" -eq 1 || ! venv_has_pip ]] && create_venv
    ensure_venv_deps
  else
    burp_warn "No .venv — set BURP_MCP_PYTHON=$SYS_PY in config/local.env if you want this sticky."
  fi
  exit 0
fi

# Nothing ready — need a venv (or install into override)
burp_warn "No Python with full MCP deps yet (need: mcp, pyyaml, httpx)."

if [[ -n "$OVERRIDE_PY" ]]; then
  burp_info "Override exists but is missing packages: $OVERRIDE_PY"
  if ask_yn "Install requirements into that env instead of creating .venv?" "n"; then
    burp_info "Installing into $OVERRIDE_PY"
    "$OVERRIDE_PY" -m pip install -q -U pip
    "$OVERRIDE_PY" -m pip install -q -r "$REQ"
    burp_ok "Ready via override: $OVERRIDE_PY"
    exit 0
  fi
fi

burp_info "Creating repo .venv (recommended)"
[[ "$HAS_VENV" -eq 0 || "$VENV_BROKEN" -eq 1 || ! venv_has_pip ]] && create_venv
ensure_venv_deps

if [[ ! -f "$LOCAL_ENV" ]]; then
  burp_info "Tip: cp config/local.env.example config/local.env for Windows host / port overrides"
elif [[ -n "$OVERRIDE_PY" && "$OVERRIDE_PY" != "$VENV_PY" ]]; then
  burp_warn "local.env BURP_MCP_PYTHON still overrides .venv — comment it out to use the new venv."
fi
