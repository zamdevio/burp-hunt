#!/usr/bin/env bash
# Shared state for scripts/setup/burp/*.sh (sourced, not executed).
# shellcheck shell=bash

[[ -n "${_BURP_COMMON_LOADED:-}" ]] && return 0
_BURP_COMMON_LOADED=1

BURP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP_DIR="$(cd "$BURP_DIR/.." && pwd)"
# shellcheck source=../lib.sh
source "$SETUP_DIR/lib.sh"
# shellcheck source=../../lib/help.sh
source "$SETUP_DIR/../lib/help.sh"

ROOT="$(burp_repo_root)"
LOCAL_ENV="$(burp_local_env_path)"
PLATFORMS_DIR="$SETUP_DIR/platforms"
# Windows launcher pack (bat/vbs/icon/loader)
WIN_TMPL="$PLATFORMS_DIR/windows"
# Native macOS/Linux launcher pack
UNIX_TMPL="$PLATFORMS_DIR/unix"
# Shared jar staging (gitignored blobs)
STAGING_DIR="$PLATFORMS_DIR/staging/burp"

# CLI / session flags (set by main.sh)
DO_CHECK=0
DO_FETCH_JAR=0
FORCE=0
ASSUME_YES=0
SKIP_SHORTCUT=0
SHORTCUT_NAME="Burp Suite Professional"
CLI_BURP_HOME=""

# When the default Burp home would land inside the repo itself (e.g. repo
# cloned to ~/BurpSuite), runtime files go to a gitignored subdir instead of
# polluting the repo tree. Name is env-overridable (BURP_HOME_SUBDIR=app).
BURP_HOME_SUBDIR="${BURP_HOME_SUBDIR:-app}"
# Internal override once the collision choice has been made (auto or prompted).
BURP_HOME_CHOICE=""
# Set when the resolved default home collided with the repo root.
BURP_HOME_COLLIDES=0

# Staged jar download — PortSwigger Desktop JAR (product=desktop&type=Jar).
BURP_JAR_DOWNLOAD_URL="https://portswigger.net/burp/releases/download?product=desktop&type=Jar"
BURP_JAR_RELEASES_API="https://portswigger.net/burp/releases/data?pageSize=15"
BURP_JAR_RELEASES_WEB="https://portswigger.net/burp/releases"
# Reject HTML/error bodies (real Desktop jar is hundreds of MiB)
BURP_JAR_MIN_BYTES=$((50 * 1024 * 1024))
# Optional: BURP_JAR_COOKIE / BURP_JAR_COOKIE_FILE for curl -b if needed

# Discover results
WIN_HOME=""
WSL_HOME=""
JAR_BASE=""
EXE_BASE=""
JAVA_WIN=""
# Cache Windows java.exe across discover() calls (PowerShell from WSL is flaky/slow)
_JAVA_WIN_CACHE=""
HOST_PLATFORM=""

# True if path exists and size > 0.
burp_file_nonempty() {
  local f=$1
  [[ -f "$f" && -s "$f" ]]
}

# Human size for inventory (B / KiB / MiB — small files like burploader stay readable).
burp_file_size() {
  local f=$1 bytes
  bytes="$(wc -c <"$f" 2>/dev/null | tr -d ' ')" || return 1
  if ((bytes < 1024)); then
    printf '%s B' "$bytes"
  elif ((bytes < 1024 * 1024)); then
    awk -v b="$bytes" 'BEGIN { printf "%.1f KiB", b / 1024 }'
  else
    awk -v b="$bytes" 'BEGIN { printf "%.1f MiB", b / 1024 / 1024 }'
  fi
}

# Back-compat name used across burp/*.sh
burp_file_mib() {
  burp_file_size "$@"
}

# JDK guidance — platform-aware (Windows Temurin / WSL+Linux apt / macOS brew).
BURP_ADOPTIUM_JDK21_URL="https://adoptium.net/temurin/releases?version=21&os=any&arch=any"

burp_print_java_guidance() {
  local plat
  plat="$(burp_host_platform)"
  burp_info "JDK 21 recommended for Burp + burploader (platform: $plat)"
  case "$plat" in
    wsl)
      printf '  Windows host (runs Burp / KeygenForm) — Temurin 21:\n'
      printf '    %s\n' "$BURP_ADOPTIUM_JDK21_URL"
      printf '    Install the Windows x64 JDK .msi, then reopen terminals.\n'
      printf '    Note: java may work in PowerShell 7 but be invisible to powershell.exe from WSL;\n'
      printf '    setup scans Program Files directly (does not rely on Windows PATH via WSL).\n'
      printf '  WSL (builds burploader via javac) — OpenJDK 21:\n'
      printf '    sudo apt update && sudo apt install -y openjdk-21-jdk\n'
      printf '    If multiple JDKs are installed, pick 21:\n'
      printf '      sudo update-java-alternatives --list\n'
      printf '      sudo update-java-alternatives --set java-1.21.0-openjdk-amd64\n'
      printf '      # or interactive: sudo update-alternatives --config java\n'
      printf '      #                sudo update-alternatives --config javac\n'
      ;;
    linux)
      printf '  Linux (Burp + loader on this host) — OpenJDK 21:\n'
      printf '    sudo apt update && sudo apt install -y openjdk-21-jdk\n'
      printf '    If multiple JDKs are installed, pick 21:\n'
      printf '      sudo update-java-alternatives --list\n'
      printf '      sudo update-java-alternatives --set java-1.21.0-openjdk-amd64\n'
      printf '      # or interactive: sudo update-alternatives --config java\n'
      printf '      #                sudo update-alternatives --config javac\n'
      printf '  Or Temurin: %s\n' "$BURP_ADOPTIUM_JDK21_URL"
      ;;
    macos)
      printf '  macOS (Burp + loader on this host) — Temurin 21:\n'
      printf '    brew install --cask temurin@21\n'
      printf '    # or: %s\n' "$BURP_ADOPTIUM_JDK21_URL"
      printf '    java -version && javac -version   # expect 21.x\n'
      ;;
    *)
      printf '  Install JDK 21 (Temurin/OpenJDK), then re-run setup:\n'
      printf '    %s\n' "$BURP_ADOPTIUM_JDK21_URL"
      ;;
  esac
  printf '  java -version && javac -version   # expect 17–21 (not 25+)\n'
}

# Major version from a java/javac binary (stdout). Empty on failure.
burp_java_major() {
  local bin=$1 line major
  [[ -n "$bin" ]] || return 1
  command -v "$bin" >/dev/null 2>&1 || [[ -f "$bin" ]] || return 1
  line="$("$bin" -version 2>&1 | head -n1)" || return 1
  # java: openjdk version "21.0.12" / java version "1.8.0_392"
  # javac: javac 21.0.12
  if [[ "$line" =~ version\ \"1\.([0-9]+) ]]; then
    major="${BASH_REMATCH[1]}"
  elif [[ "$line" =~ version\ \"([0-9]+) ]]; then
    major="${BASH_REMATCH[1]}"
  elif [[ "$line" =~ ^javac[[:space:]]+([0-9]+) ]]; then
    major="${BASH_REMATCH[1]}"
  elif [[ "$line" =~ ^java[[:space:]]+([0-9]+) ]]; then
    major="${BASH_REMATCH[1]}"
  else
    return 1
  fi
  printf '%s' "$major"
}

# True if major is in the supported loader/Burp range (17–21).
burp_java_major_ok() {
  local major=$1
  [[ -n "$major" ]] || return 1
  ((major >= 17 && major <= 21))
}

burp_require_yes() {
  local prompt=$1
  if [[ "$ASSUME_YES" -eq 1 ]]; then
    return 0
  fi
  if [[ -t 0 ]]; then
    burp_confirm "$prompt"
    return $?
  fi
  burp_err "No TTY — pass -y"
  return 1
}
