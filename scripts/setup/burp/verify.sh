#!/usr/bin/env bash
# --check / --verify
# shellcheck shell=bash

do_verify() {
  local fail=0 warn=0
  local jar_path bat vbs sh_launcher loader ico ini bytes

  discover || return 1
  print_inventory
  echo

  if [[ ! -d "$WSL_HOME" ]]; then
    burp_err "Burp home missing: $WSL_HOME"
    burp_info "Create $WIN_HOME and place burpsuite_pro_*.jar (or official .exe) there, then re-run"
    fail=$((fail + 1))
  else
    burp_ok "Home exists"
  fi

  if [[ -z "$JAR_BASE" && -z "$EXE_BASE" ]]; then
    burp_err "No burpsuite*.jar or BurpSuite*.exe in Burp home"
    burp_info "Place the jar or exe in: $WIN_HOME"
    fail=$((fail + 1))
  else
    [[ -n "$EXE_BASE" ]] && burp_ok "Exe: $EXE_BASE"
    if [[ -n "$JAR_BASE" ]]; then
      jar_path="$WSL_HOME/$JAR_BASE"
      if ! burp_file_nonempty "$jar_path"; then
        burp_err "Jar missing or empty: $jar_path"
        fail=$((fail + 1))
      else
        bytes="$(wc -c <"$jar_path" | tr -d ' ')"
        # Pro jar is hundreds of MiB; anything tiny is almost certainly wrong
        if [[ "$bytes" -lt 50000000 ]]; then
          burp_warn "Jar looks small (${bytes} bytes) — expected a full Burp pro/community build"
          warn=$((warn + 1))
        else
          burp_ok "Jar: $JAR_BASE ($(burp_file_size "$jar_path"))"
        fi
      fi
    fi
  fi

  if [[ -n "$JAR_BASE" && -z "$JAVA_WIN" ]]; then
    if burp_burp_on_windows; then
      burp_err "java.exe not found on Windows — required to run Burp / KeygenForm"
    else
      burp_err "java not found on this host — required to run Burp / KeygenForm"
    fi
    burp_print_java_guidance
    fail=$((fail + 1))
  elif [[ -n "$JAVA_WIN" ]]; then
    local major=""
    if major="$(java_launch_major "$JAVA_WIN" 2>/dev/null)"; then
      if burp_java_major_ok "$major"; then
        burp_ok "Java: $JAVA_WIN (major $major)"
      else
        burp_warn "Java major $major at $JAVA_WIN — prefer Temurin/OpenJDK 17–21 (21 recommended)"
        burp_print_java_guidance
        warn=$((warn + 1))
      fi
    else
      burp_ok "Java: $JAVA_WIN"
    fi
  fi

  # Local javac used to build burploader.jar
  if [[ -n "$JAR_BASE" ]]; then
    local jc_major=""
    if ! command -v javac >/dev/null 2>&1; then
      burp_warn "javac not found on this host — needed to build burploader.jar"
      burp_print_java_guidance
      warn=$((warn + 1))
    elif jc_major="$(burp_java_major javac 2>/dev/null)"; then
      if burp_java_major_ok "$jc_major"; then
        burp_ok "javac major $jc_major (loader builds)"
      else
        burp_warn "javac major $jc_major — loader needs JDK 17–21 (JDK 25+ dropped internal ASM)"
        burp_print_java_guidance
        warn=$((warn + 1))
      fi
    fi
  fi

  bat="$WSL_HOME/burpsuite.bat"
  vbs="$WSL_HOME/burpsuite-hidden.vbs"
  sh_launcher="$WSL_HOME/burpsuite.sh"
  loader="$WSL_HOME/burploader.jar"
  ico="$WSL_HOME/icon.ico"
  ini="$WSL_HOME/.burp.config.ini"

  if burp_burp_on_windows; then
    if [[ -f "$bat" ]]; then
      if [[ -n "$JAR_BASE" ]]; then
        if ! grep -qF -- '-jar burploader.jar' "$bat" 2>/dev/null; then
          burp_err "burpsuite.bat missing KeygenForm launch ('-jar burploader.jar') — re-run with --force"
          fail=$((fail + 1))
        elif ! grep -qF "$JAR_BASE" "$bat" 2>/dev/null; then
          burp_warn "burpsuite.bat does not reference $JAR_BASE — re-run with --force to refresh"
          warn=$((warn + 1))
        else
          burp_ok "burpsuite.bat OK (KeygenForm + $JAR_BASE)"
        fi
      else
        burp_ok "burpsuite.bat present"
      fi
    else
      burp_warn "burpsuite.bat missing — run without --check to create"
      warn=$((warn + 1))
    fi

    if [[ -f "$vbs" ]]; then
      burp_ok "burpsuite-hidden.vbs present"
    else
      burp_warn "burpsuite-hidden.vbs missing — run without --check to create"
      warn=$((warn + 1))
    fi
  else
    if [[ -f "$sh_launcher" ]]; then
      if ! grep -qF -- '-jar burploader.jar' "$sh_launcher" 2>/dev/null; then
        burp_err "burpsuite.sh missing KeygenForm launch — re-run with --force"
        fail=$((fail + 1))
      else
        burp_ok "burpsuite.sh OK (KeygenForm)"
      fi
    else
      burp_warn "burpsuite.sh missing — run without --check to create"
      warn=$((warn + 1))
    fi
  fi

  if [[ -n "$JAR_BASE" ]]; then
    if burp_file_nonempty "$loader"; then
      burp_ok "burploader.jar present ($(burp_file_size "$loader"))"
      if [[ ! -f "$ini" ]]; then
        burp_warn ".burp.config.ini missing — run burp/main.sh to write defaults (auto_run=0, ignore=0)"
        warn=$((warn + 1))
      else
        burp_ok ".burp.config.ini present"
      fi
    else
      burp_err "burploader.jar missing or empty — run burp/main.sh to build/copy"
      fail=$((fail + 1))
    fi
  fi

  # Ambiguity: more than one burpsuite*.jar in home
  if [[ -d "$WSL_HOME" ]]; then
    local -a home_jars=()
    local jf
    shopt -s nullglob
    home_jars=("$WSL_HOME"/burpsuite*.jar)
    shopt -u nullglob
    if [[ ${#home_jars[@]} -gt 1 ]]; then
      burp_warn "Multiple Burp jars in home (${#home_jars[@]}) — re-run with --force and pick one (extras are pruned)"
      for jf in "${home_jars[@]}"; do
        printf '    - %s (%s)\n' "$(basename "$jf")" "$(burp_file_size "$jf" 2>/dev/null || echo '?')"
      done
      warn=$((warn + 1))
    fi
  fi

  if [[ -f "$ico" ]]; then
    burp_ok "icon.ico present"
  else
    burp_warn "icon.ico missing — run burp/main.sh to copy from scripts/setup/platforms/windows/"
    warn=$((warn + 1))
  fi

  echo
  if [[ "$fail" -gt 0 ]]; then
    burp_err "Verify failed: $fail error(s), $warn warning(s)"
    return 1
  fi
  if [[ "$warn" -gt 0 ]]; then
    burp_warn "Verify OK with $warn warning(s)"
    return 0
  fi
  burp_ok "Verify passed"
  return 0
}
