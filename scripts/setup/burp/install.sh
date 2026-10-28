#!/usr/bin/env bash
# Default action: wire runners + shortcut into Burp home.
# shellcheck shell=bash

do_install() {
  local plat runners_prompt
  # Collision-aware home resolution (auto app/ with -y, prompt otherwise).
  # Decided once, before discover(); --check never reaches here.
  burp_resolve_home_choice || return 1
  discover || return 1
  print_inventory
  echo
  plat="${HOST_PLATFORM:-$(burp_host_platform)}"

  # JDK 17–21 preflight for the loader build (before any big downloads).
  burp_ensure_java_ok || return 1
  echo

  if [[ ! -d "$WSL_HOME" ]]; then
    burp_info "Creating Burp home: $WSL_HOME"
    mkdir -p "$WSL_HOME"
  fi

  ensure_staged_jar || return 1
  discover || return 1
  print_inventory
  echo

  if [[ -z "$JAR_BASE" && -z "$EXE_BASE" ]]; then
    burp_err "Nothing to launch in $WSL_HOME"
    burp_info "Add burpsuite_*.jar under scripts/setup/platforms/staging/burp/ or in Burp home:"
    burp_info "  $WIN_HOME"
    local latest=""
    latest="$(burp_resolve_latest_pro_version 2>/dev/null || true)"
    if [[ -n "$latest" ]]; then
      burp_info "Latest Desktop JAR on PortSwigger: $latest"
      burp_info "Install / upgrade: ./scripts/setup/burp/main.sh --force -y"
    else
      burp_info "Or: ./scripts/setup/burp/main.sh --fetch-jar -y"
    fi
    return 1
  fi

  if [[ -n "$JAR_BASE" ]]; then
    if ! burp_file_nonempty "$WSL_HOME/$JAR_BASE"; then
      burp_err "Jar missing or empty: $WSL_HOME/$JAR_BASE"
      return 1
    fi
  fi

  if [[ -n "$JAR_BASE" && -z "$JAVA_WIN" ]]; then
    if burp_burp_on_windows; then
      burp_err "java.exe required to launch Burp / KeygenForm — install a JDK on Windows first"
    else
      burp_err "java required to launch Burp / KeygenForm — install JDK 21 on this host"
    fi
    burp_print_java_guidance
    return 1
  fi
  if [[ -n "$JAVA_WIN" ]]; then
    local major=""
    if major="$(java_launch_major "$JAVA_WIN" 2>/dev/null)" && ! burp_java_major_ok "$major"; then
      burp_warn "Java major $major — Temurin/OpenJDK 21 recommended for Burp"
      burp_print_java_guidance
    fi
  fi

  if burp_burp_on_windows; then
    if [[ -n "$JAR_BASE" && -f "$WSL_HOME/burpsuite.bat" && "$FORCE" -ne 1 ]]; then
      if ! grep -qF -- '-jar burploader.jar' "$WSL_HOME/burpsuite.bat" 2>/dev/null; then
        burp_err "Existing bat is not wired to KeygenForm (java -jar burploader.jar) — re-run with --force"
        return 1
      fi
    fi
    runners_prompt="Write runners under $WIN_HOME (loader, bat, vbs, icon, shortcut)?"
  else
    if [[ -n "$JAR_BASE" && -f "$WSL_HOME/burpsuite.sh" && "$FORCE" -ne 1 ]]; then
      if ! grep -qF -- '-jar burploader.jar' "$WSL_HOME/burpsuite.sh" 2>/dev/null; then
        burp_err "Existing burpsuite.sh is not wired to KeygenForm — re-run with --force"
        return 1
      fi
    fi
    runners_prompt="Write runners under $WIN_HOME (loader, burpsuite.sh, icon)?"
  fi

  if ! burp_require_yes "$runners_prompt"; then
    burp_info "Aborted"
    return 0
  fi

  ensure_loader || return 1
  write_loader_config || return 1

  if burp_burp_on_windows; then
    if [[ ! -f "$WSL_HOME/burpsuite.bat" || "$FORCE" -eq 1 ]]; then
      write_bat || return 1
    else
      burp_info "Keeping existing burpsuite.bat (pass --force to overwrite)"
    fi
    if [[ ! -f "$WSL_HOME/burpsuite-hidden.vbs" || "$FORCE" -eq 1 ]]; then
      write_vbs || return 1
    else
      burp_info "Keeping existing burpsuite-hidden.vbs"
    fi
    write_icon || return 1
    if [[ "$SKIP_SHORTCUT" -eq 0 ]]; then
      write_shortcut || burp_warn "Shortcut step failed — runners are still in place"
    else
      burp_info "Skipped shortcut (--skip-shortcut)"
    fi
  else
    if [[ ! -f "$WSL_HOME/burpsuite.sh" || "$FORCE" -eq 1 ]]; then
      write_unix_launcher || return 1
    else
      burp_info "Keeping existing burpsuite.sh (pass --force to overwrite)"
    fi
    write_icon || true
    if [[ "$SKIP_SHORTCUT" -eq 0 ]]; then
      write_desktop_launcher || burp_warn "Desktop entry step failed — runners are still in place"
    else
      burp_info "Skipped desktop entry (--skip-shortcut)"
    fi
  fi

  persist_local_env || return 1

  echo
  burp_ok "Burp wiring done ($plat) — verifying…"
  echo
  do_verify || {
    burp_err "Post-install verify failed"
    return 1
  }
  if burp_burp_on_windows; then
    burp_info "Start Burp, enable MCP, then: ./scripts/setup/env.sh --check"
  else
    burp_info "Start: $WSL_HOME/burpsuite.sh   then enable MCP and ./scripts/setup/env.sh --check"
  fi
}
