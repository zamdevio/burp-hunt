#!/usr/bin/env bash
# Shared helpers for scripts/setup/*.sh
#
# Keep this file small. Platform-specific logic lives under wsl/:
#   wsl/net.sh       — WSL gateway / subnet / .wslconfig mode
#   wsl/firewall.sh  — WSL→Windows MCP firewall diagnose helpers
#
set -euo pipefail

_SETUP_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../lib/repo.sh
source "$_SETUP_LIB_DIR/../lib/repo.sh"

# --- logging ---------------------------------------------------------------

burp_info()  { printf '\033[1;34m[INFO]\033[0m %s\n' "$*"; }
burp_ok()    { printf '\033[1;32m[OK]\033[0m %s\n' "$*"; }
burp_warn()  { printf '\033[1;33m[WARN]\033[0m %s\n' "$*"; }
burp_err()   { printf '\033[1;31m[ERR]\033[0m %s\n' "$*" >&2; }
burp_skip()  { printf '\033[1;90m[SKIP]\033[0m %s — %s\n' "$1" "$2"; }

# Aligned key/value detail line (under a section heading).
burp_kv() { printf '  %-22s %s\n' "$1" "$2"; }

# Opt-in verbose traces: BURP_LOG_DEBUG=1
burp_debug() {
  [[ "${BURP_LOG_DEBUG:-0}" == "1" ]] || return 0
  printf '\033[1;90m[DEBUG]\033[0m %s\n' "$*" >&2
}

# --- env / python ----------------------------------------------------------

burp_load_local_env() {
  local root env_file
  root="$(burp_repo_root)"
  env_file="$root/config/local.env"
  if [[ -f "$env_file" ]]; then
    set -a
    # shellcheck disable=SC1090
    source "$env_file"
    set +a
  fi
}

burp_resolve_python() {
  burp_load_local_env
  local root py plat
  root="$(burp_repo_root)"
  plat="$(burp_host_platform)"
  if [[ -n "${BURP_MCP_PYTHON:-}" && -x "${BURP_MCP_PYTHON}" ]]; then
    printf '%s' "$BURP_MCP_PYTHON"
    return
  fi
  if [[ "$plat" == "windows" ]]; then
    py="$root/.venv/Scripts/python.exe"
  else
    py="$root/.venv/bin/python"
  fi
  if [[ -x "$py" ]]; then
    printf '%s' "$py"
    return
  fi
  if command -v python3 >/dev/null 2>&1; then
    command -v python3
    return
  fi
  if command -v python >/dev/null 2>&1; then
    command -v python
    return
  fi
  if command -v py >/dev/null 2>&1; then
    py="$(py -3 -c 'import sys; print(sys.executable)' 2>/dev/null | tr -d '\r' || true)"
    if [[ -n "$py" && -x "$py" ]]; then
      printf '%s' "$py"
      return
    fi
  fi
  return 1
}

# --- platform --------------------------------------------------------------

# Host platform for setup/guidance: wsl | macos | linux | windows | unknown
burp_host_platform() {
  local uname_s
  uname_s="$(uname -s 2>/dev/null || echo unknown)"
  case "$uname_s" in
    Darwin) printf 'macos'; return 0 ;;
    MINGW*|MSYS*|CYGWIN*) printf 'windows'; return 0 ;;
    Linux)
      if [[ -n "${WSL_DISTRO_NAME:-}" ]] ||
         grep -qiE 'microsoft|wsl' /proc/version 2>/dev/null ||
         [[ -d /mnt/c/Windows ]]; then
        printf 'wsl'
      else
        printf 'linux'
      fi
      return 0
      ;;
    *) printf 'unknown'; return 0 ;;
  esac
}

burp_is_wsl() {
  [[ "$(burp_host_platform)" == "wsl" ]]
}

# True when Burp runs on a paired Windows host (WSL bridge setup).
burp_burp_on_windows() {
  case "$(burp_host_platform)" in
    wsl|windows) return 0 ;;
    *) return 1 ;;
  esac
}

# Return 0 on WSL; otherwise print [SKIP] and return 1.
# Usage: burp_require_wsl "feature name" || return 0/1
burp_require_wsl() {
  local feature=${1:-"this feature"}
  if burp_is_wsl; then
    return 0
  fi
  burp_skip "$feature" "requires WSL (platform=$(burp_host_platform))"
  return 1
}

# --- MCP connect -----------------------------------------------------------

# Best MCP TCP connect host for this machine (probe-first).
# Probe order when Burp may be up: explicit env → 127.0.0.1 → (WSL) gateway.
# Offline: native hosts → 127.0.0.1; WSL → explicit → mirrored → gateway.
burp_detect_windows_host() {
  local port explicit gateway plat
  plat="$(burp_host_platform)"
  port="$(burp_detect_mcp_port)"
  explicit="${BURP_MCP_WINDOWS_HOST:-}"

  # Native macOS / Linux / Windows: Burp listens on this host
  if [[ "$plat" == "macos" || "$plat" == "linux" || "$plat" == "windows" ]]; then
    if [[ -n "$explicit" ]] && burp_tcp_open "$explicit" "$port"; then
      printf '%s' "$explicit"
      return 0
    fi
    if burp_tcp_open "127.0.0.1" "$port"; then
      printf '%s' "127.0.0.1"
      return 0
    fi
    if [[ -n "$explicit" ]]; then
      printf '%s' "$explicit"
      return 0
    fi
    printf '%s' "127.0.0.1"
    return 0
  fi

  # WSL ↔ Windows Burp
  gateway="$(burp_detect_gateway_ip || true)"

  if [[ -n "$explicit" ]] && burp_tcp_open "$explicit" "$port"; then
    printf '%s' "$explicit"
    return 0
  fi
  if burp_tcp_open "127.0.0.1" "$port"; then
    printf '%s' "127.0.0.1"
    return 0
  fi
  if [[ -n "$gateway" ]] && burp_tcp_open "$gateway" "$port"; then
    printf '%s' "$gateway"
    return 0
  fi

  if [[ -n "$explicit" ]]; then
    printf '%s' "$explicit"
    return 0
  fi
  case "$(burp_wsl_networking_mode 2>/dev/null || echo unknown)" in
    mirrored)
      printf '%s' "127.0.0.1"
      return 0
      ;;
  esac
  if [[ -n "$gateway" ]]; then
    printf '%s' "$gateway"
    return 0
  fi
  return 1
}

burp_detect_mcp_port() {
  printf '%s' "${BURP_MCP_PORT:-9876}"
}

# Load local.env, probe host/port, export connect vars for bridge + check/test.
burp_export_mcp_connect_env() {
  local host port
  burp_load_local_env
  port="$(burp_detect_mcp_port)"
  host="$(burp_detect_windows_host)" || host=""
  [[ -n "$host" ]] || return 1
  export BURP_MCP_WINDOWS_HOST="$host"
  export BURP_MCP_PORT="$port"
  export BURP_MCP_HOST_HEADER="127.0.0.1:${port}"
  export BURP_MCP_ORIGIN="http://127.0.0.1:${port}"
  burp_debug "MCP connect host=$host port=$port Host=${BURP_MCP_HOST_HEADER}"
}

# TCP probe host:port. Args: host port [timeout_secs]
burp_tcp_open() {
  local host=$1 port=$2 timeout=${3:-2}
  [[ -n "$host" && -n "$port" ]] || return 1
  if command -v nc >/dev/null 2>&1; then
    nc -z -w "$timeout" "$host" "$port" 2>/dev/null
    return $?
  fi
  timeout "$timeout" bash -c "echo >/dev/tcp/${host}/${port}" 2>/dev/null
}

burp_local_env_path() {
  printf '%s/config/local.env' "$(burp_repo_root)"
}

# --- Windows path helpers (WSL / Git-Bash) ---------------------------------

# Windows USERPROFILE via PowerShell. Empty if unavailable.
burp_win_userprofile() {
  if ! command -v powershell.exe >/dev/null 2>&1; then
    return 1
  fi
  powershell.exe -NoProfile -Command '[Environment]::GetFolderPath("UserProfile")' 2>/dev/null \
    | tr -d '\r\0' | head -n1
}

burp_win_desktop() {
  if ! command -v powershell.exe >/dev/null 2>&1; then
    return 1
  fi
  powershell.exe -NoProfile -Command '[Environment]::GetFolderPath("Desktop")' 2>/dev/null \
    | tr -d '\r\0' | head -n1
}

# C:\Users\x → /mnt/c/Users/x
burp_win_to_wsl() {
  local p=$1 drive rest
  p="${p//\\//}"
  if [[ "$p" =~ ^([A-Za-z]):/(.*)$ ]]; then
    drive="$(echo "${BASH_REMATCH[1]}" | tr '[:upper:]' '[:lower:]')"
    rest="${BASH_REMATCH[2]}"
    printf '/mnt/%s/%s' "$drive" "$rest"
    return 0
  fi
  printf '%s' "$1"
}

# /mnt/c/... → C:\... ; other WSL paths via wslpath -w when available.
burp_wsl_to_win() {
  local p=$1
  if [[ "$p" =~ ^/mnt/([a-zA-Z])/(.*)$ ]]; then
    local drive rest
    drive="$(echo "${BASH_REMATCH[1]}" | tr '[:lower:]' '[:upper:]')"
    rest="${BASH_REMATCH[2]//\//\\}"
    printf '%s:\\%s' "$drive" "$rest"
    return 0
  fi
  if [[ "$p" =~ ^[A-Za-z]: ]]; then
    printf '%s' "${p//\//\\}"
    return 0
  fi
  if command -v wslpath >/dev/null 2>&1; then
    wslpath -w "$p" 2>/dev/null | tr -d '\r' | head -n1
    return $?
  fi
  return 1
}

# --- local.env file helpers ------------------------------------------------

burp_env_file_get() {
  local file=$1 key=$2
  [[ -f "$file" ]] || return 0
  while IFS= read -r line || [[ -n "$line" ]]; do
    [[ "$line" =~ ^[[:space:]]*# ]] && continue
    [[ "$line" =~ ^[[:space:]]*$ ]] && continue
    if [[ "$line" =~ ^[[:space:]]*${key}=(.*)$ ]]; then
      printf '%s' "${BASH_REMATCH[1]}"
      return 0
    fi
  done < "$file"
}

# Set or replace KEY=value; preserve other lines.
# Windows paths like C:\... → C:/... so bash source does not eat backslashes.
burp_env_file_set() {
  local file=$1 key=$2 value=$3
  local tmp line found=0
  if [[ "$value" =~ ^[A-Za-z]: ]]; then
    value="${value//\\//}"
  fi
  tmp="$(mktemp)"
  if [[ -f "$file" ]]; then
    while IFS= read -r line || [[ -n "$line" ]]; do
      if [[ "$line" =~ ^[[:space:]]*${key}= ]]; then
        printf '%s=%s\n' "$key" "$value" >> "$tmp"
        found=1
      else
        printf '%s\n' "$line" >> "$tmp"
      fi
    done < "$file"
  fi
  if [[ "$found" -eq 0 ]]; then
    printf '%s=%s\n' "$key" "$value" >> "$tmp"
  fi
  mkdir -p "$(dirname "$file")"
  mv "$tmp" "$file"
}

# --- platform modules (after core helpers they depend on) ------------------

# shellcheck source=wsl/net.sh
source "$_SETUP_LIB_DIR/wsl/net.sh"
# shellcheck source=wsl/firewall.sh
source "$_SETUP_LIB_DIR/wsl/firewall.sh"
