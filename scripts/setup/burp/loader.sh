#!/usr/bin/env bash
# Build/copy burploader.jar into Burp home.
# shellcheck shell=bash

ensure_loader() {
  local loader_dir="$WIN_TMPL/loader"
  local dist_jar="$loader_dir/dist/burploader.jar"
  local dst="$WSL_HOME/burploader.jar"
  local build_sh="$loader_dir/build.sh"
  local major=""

  if [[ -z "$JAR_BASE" ]]; then
    return 0
  fi

  if [[ ! -f "$dist_jar" || "$FORCE" -eq 1 ]]; then
    [[ -f "$build_sh" ]] || {
      burp_err "Missing loader build script: $build_sh"
      return 1
    }
    if ! command -v javac >/dev/null 2>&1; then
      burp_err "javac not found in WSL — cannot build burploader.jar"
      burp_print_java_guidance
      return 1
    fi
    if major="$(burp_java_major javac 2>/dev/null)"; then
      if ! burp_java_major_ok "$major"; then
        burp_err "WSL javac major $major — burploader needs JDK 17–21 (JDK 25+ removed internal ASM)"
        burp_print_java_guidance
        return 1
      fi
    fi
    burp_info "Building loader → $dist_jar"
    bash "$build_sh" || {
      burp_err "loader build failed"
      burp_print_java_guidance
      return 1
    }
  fi

  burp_file_nonempty "$dist_jar" || {
    burp_err "Expected non-empty $dist_jar after build"
    return 1
  }

  if [[ -f "$dst" && "$FORCE" -ne 1 ]]; then
    if [[ "$dist_jar" -nt "$dst" ]]; then
      cp -f "$dist_jar" "$dst"
      burp_ok "Updated $dst (newer build)"
    else
      burp_info "Keeping existing burploader.jar (pass --force to rebuild/overwrite)"
    fi
  else
    cp -f "$dist_jar" "$dst"
    burp_ok "Wrote $dst ($(burp_file_size "$dst"))"
  fi

  burp_file_nonempty "$dst" || {
    burp_err "burploader.jar missing or empty after copy: $dst"
    return 1
  }
}
