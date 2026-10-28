#!/usr/bin/env bash
# Loader build requires a local JDK 17–21 (javac). Detect it before building;
# if missing/wrong, offer a known installer (mise preferred — user-space, no
# sudo — then apt/dnf/brew) or print manual guidance.
#   -y / --yes  → auto-run the safe helper (mise) without asking
#   interactive → ask before running the helper, then confirm continue
#   no TTY, no -y → guide only, never blocks (loader build reports if still bad)
# shellcheck shell=bash

# True if the local javac (loader build tool) is usable: major 17–21.
burp_local_javac_ok() {
  local javac major
  javac="$(command -v javac 2>/dev/null || true)"
  [[ -n "$javac" ]] || return 1
  major="$(burp_java_major "$javac" 2>/dev/null || true)"
  burp_java_major_ok "$major"
}

# Current local javac info for messages. Prints "NAME (major M)" or "none".
burp_local_javac_label() {
  local javac major
  javac="$(command -v javac 2>/dev/null || true)"
  if [[ -z "$javac" ]]; then
    printf 'none'
    return 0
  fi
  if major="$(burp_java_major "$javac" 2>/dev/null || true)"; then
    printf '%s (major %s)' "$javac" "$major"
  else
    printf '%s' "$javac"
  fi
}

# Print best-known install commands for a JDK 17–21 on this host. Sets
# BURP_JAVA_INSTALL_CMD to a non-sudo user-space helper when one exists (mise).
burp_java_install_hint() {
  local plat
  plat="$(burp_host_platform)"
  BURP_JAVA_INSTALL_CMD=""

  if command -v mise >/dev/null 2>&1; then
    burp_info "mise detected — install/activate JDK 21 (user-space, no sudo):"
    printf '    mise install java@21 && mise use -g java@21\n'
    BURP_JAVA_INSTALL_CMD="mise use -g java@21"
  fi

  case "$plat" in
    macos)
      if command -v brew >/dev/null 2>&1; then
        burp_info "Or via Homebrew:"
        printf '    brew install --cask temurin@21\n'
      fi
      ;;
    linux|wsl)
      if command -v dnf >/dev/null 2>&1; then
        burp_info "Or via dnf:"
        printf '    sudo dnf install -y java-21-openjdk-devel\n'
      elif command -v apt-get >/dev/null 2>&1; then
        burp_info "Or via apt:"
        printf '    sudo apt-get update && sudo apt-get install -y openjdk-21-jdk\n'
      fi
      if [[ "$plat" == "wsl" ]]; then
        burp_info "Windows host runtime JDK (Temurin 21 .msi) — install on Windows:"
        printf '    %s\n' "$BURP_ADOPTIUM_JDK21_URL"
      fi
      ;;
  esac

  burp_print_java_guidance
}

# Run a known helper to provision JDK 21. Returns 0 once javac is OK.
burp_run_java_helper() {
  local cmd=$1
  burp_info "Running: $cmd"
  case "$cmd" in
    mise\ use*)
      mise use -g java@21 >/dev/null 2>&1 || true
      ;;
    sudo*)
      bash -c "$cmd" || return 1
      ;;
    brew*)
      bash -c "$cmd" || return 1
      ;;
    *)
      bash -c "$cmd" || return 1
      ;;
  esac
  if burp_local_javac_ok; then
    return 0
  fi
  # mise may have installed java but the current shell has a cached/older lookup.
  # Prepend mise bin-paths so shims resolve from this shell immediately.
  if [[ "$cmd" == mise\ use* ]] && command -v mise >/dev/null 2>&1; then
    local bp
    while IFS= read -r bp; do
      [[ -d "$bp" && ":$PATH:" != *":$bp:"* ]] && PATH="$bp:$PATH"
    done < <(mise bin-paths 2>/dev/null || true)
    hash -r 2>/dev/null || true
    if burp_local_javac_ok; then
      return 0
    fi
  fi
  return 1
}

# Preflight for the loader build. Warns/installs/guides; may ask to continue.
# Returns 0 to proceed, 1 only when the user explicitly chooses to abort.
burp_ensure_java_ok() {
  local javac major

  if burp_local_javac_ok; then
    burp_ok "Loader JDK OK: $(burp_local_javac_label)"
    return 0
  fi

  javac="$(command -v javac 2>/dev/null || true)"
  if [[ -n "$javac" ]]; then
    major="$(burp_java_major "$javac" 2>/dev/null || true)"
    burp_warn "Local javac is major ${major:-?} — burploader needs JDK 17–21 (JDK 25+ dropped internal ASM)"
  else
    burp_warn "javac not found on this host — cannot build burploader.jar"
  fi
  echo
  burp_java_install_hint
  echo

  # -y / --yes: auto-run the safe user-space helper (mise), no questions.
  if [[ "$ASSUME_YES" -eq 1 ]]; then
    if [[ -n "$BURP_JAVA_INSTALL_CMD" ]]; then
      if burp_run_java_helper "$BURP_JAVA_INSTALL_CMD"; then
        burp_ok "Loader JDK 21 provisioned (${BURP_JAVA_INSTALL_CMD})"
        return 0
      fi
      burp_warn "auto-provision did not activate javac — open a new terminal, then re-run: ./scripts/setup/burp/main.sh -y"
    fi
    burp_warn "Continuing with ${javac:-no javac} — loader build may fail until JDK 17–21 is installed"
    return 0
  fi

  # Interactive
  if [[ -t 0 ]]; then
    if [[ -n "$BURP_JAVA_INSTALL_CMD" ]]; then
      if burp_confirm "Install JDK 21 now via ${BURP_JAVA_INSTALL_CMD}?"; then
        if burp_run_java_helper "$BURP_JAVA_INSTALL_CMD"; then
          burp_ok "Loader JDK 21 provisioned (${BURP_JAVA_INSTALL_CMD})"
          return 0
        fi
        burp_warn "Install did not finish — open a new terminal and re-run, or continue below."
      fi
    fi
    if burp_confirm "Continue anyway (loader build may fail)?"; then
      return 0
    fi
    burp_info "Install JDK 17–21 per the guidance above, then re-run: ./scripts/setup/burp/main.sh -y"
    return 1
  fi

  # No TTY, no -y: guide and continue — the loader build reports if still bad.
  burp_warn "No TTY and no -y — JDK 17–21 for the loader not confirmed (pass -y to auto-use mise). Continuing per guidance above."
  return 0
}