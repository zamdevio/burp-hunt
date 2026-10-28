#!/usr/bin/env bash
# Write runners, icon, desktop shortcut, local.env.
# shellcheck shell=bash

write_bat() {
  local bat="$WSL_HOME/burpsuite.bat"
  local tmpl

  if [[ -n "$EXE_BASE" && -z "$JAR_BASE" ]]; then
    tmpl="$WIN_TMPL/burpsuite-exe.bat.tmpl"
    [[ -f "$tmpl" ]] || { burp_err "Missing template: $tmpl"; return 1; }
    sed "s/__EXE_BASE__/${EXE_BASE}/g" "$tmpl" >"$bat"
    burp_file_nonempty "$bat" || { burp_err "Failed to write $bat"; return 1; }
    burp_ok "Wrote $bat (exe launcher)"
    return 0
  fi

  if [[ -z "$JAR_BASE" ]]; then
    burp_err "No jar to launch"
    return 1
  fi

  tmpl="$WIN_TMPL/burpsuite.bat.tmpl"
  [[ -f "$tmpl" ]] || { burp_err "Missing template: $tmpl"; return 1; }

  local java_fallback="${JAVA_WIN//\//\\}"
  local jar_esc java_esc
  jar_esc="$(printf '%s' "$JAR_BASE" | sed 's/[&\\]/\\&/g')"
  java_esc="$(printf '%s' "$java_fallback" | sed 's/[&\\]/\\&/g')"

  sed -e "s/__JAR_BASE__/${jar_esc}/g" -e "s/__JAVA_FALLBACK__/${java_esc}/g" "$tmpl" >"$bat"
  burp_file_nonempty "$bat" || { burp_err "Failed to write $bat"; return 1; }
  # -- so patterns starting with - are not parsed as grep options
  grep -qF -- '-jar burploader.jar' "$bat" || {
    burp_err "Wrote bat but KeygenForm launch missing ('-jar burploader.jar') — check template"
    return 1
  }
  grep -qF "$JAR_BASE" "$bat" || {
    burp_err "Wrote bat but jar name $JAR_BASE not found in it"
    return 1
  }
  burp_ok "Wrote $bat (KeygenForm via burploader.jar)"
}

write_unix_launcher() {
  local sh="$WSL_HOME/burpsuite.sh"
  local tmpl="$UNIX_TMPL/burpsuite.sh.tmpl"
  [[ -f "$tmpl" ]] || { burp_err "Missing template: $tmpl"; return 1; }

  local java_fallback="${JAVA_WIN:-}"
  local jar_esc java_esc
  jar_esc="$(printf '%s' "${JAR_BASE:-}" | sed 's/[&\\]/\\&/g')"
  java_esc="$(printf '%s' "$java_fallback" | sed 's/[&\\]/\\&/g')"

  sed -e "s|__JAVA_FALLBACK__|${java_esc}|g" -e "s|__JAR_BASE__|${jar_esc}|g" "$tmpl" >"$sh"
  chmod +x "$sh"
  burp_file_nonempty "$sh" || { burp_err "Failed to write $sh"; return 1; }
  grep -qF -- '-jar burploader.jar' "$sh" || {
    burp_err "Wrote launcher but KeygenForm launch missing — check template"
    return 1
  }
  burp_ok "Wrote $sh (KeygenForm via burploader.jar)"
}

write_loader_config() {
  local ini="$WSL_HOME/.burp.config.ini"
  local stale="$WSL_HOME/.burp.config.ini.ini"

  if [[ -f "$stale" ]]; then
    rm -f "$stale"
    burp_info "Removed stale $stale"
  fi

  if [[ -f "$ini" && "$FORCE" -ne 1 ]]; then
    burp_info "Keeping existing .burp.config.ini (pass --force to overwrite)"
    return 0
  fi

  cat >"$ini" <<'EOF'
auto_run=0
ignore=0
EOF
  burp_file_nonempty "$ini" || { burp_err "Failed to write $ini"; return 1; }
  burp_ok "Wrote $ini (auto_run=0, ignore=0)"
}

write_vbs() {
  local vbs="$WSL_HOME/burpsuite-hidden.vbs"
  local tmpl="$WIN_TMPL/burpsuite-hidden.vbs"
  [[ -f "$tmpl" ]] || { burp_err "Missing template: $tmpl"; return 1; }
  cp -f "$tmpl" "$vbs"
  burp_file_nonempty "$vbs" || { burp_err "Failed to write $vbs"; return 1; }
  burp_ok "Wrote $vbs"
}

write_icon() {
  local src="$WIN_TMPL/icon.ico"
  local dst="$WSL_HOME/icon.ico"
  if [[ ! -f "$src" ]]; then
    burp_warn "No template icon at $src — shortcut will use a default icon"
    return 0
  fi
  if [[ -f "$dst" && "$FORCE" -ne 1 ]]; then
    burp_info "Keeping existing icon.ico (pass --force to overwrite from template)"
    return 0
  fi
  cp -f "$src" "$dst"
  burp_file_nonempty "$dst" || { burp_err "Failed to write $dst"; return 1; }
  burp_ok "Wrote $dst"
}

write_shortcut() {
  local desktop lnk_wsl out
  desktop="$(burp_win_desktop)" || {
    burp_warn "Could not resolve Desktop folder — skip shortcut"
    return 0
  }

  lnk_wsl="$(burp_win_to_wsl "${desktop}\\${SHORTCUT_NAME}.lnk")"
  if [[ -f "$lnk_wsl" && "$FORCE" -ne 1 ]]; then
    burp_warn "Shortcut exists (pass --force to replace): ${desktop}\\${SHORTCUT_NAME}.lnk"
    return 0
  fi

  if [[ "$SHORTCUT_NAME" == *\'* || "$WIN_HOME" == *\'* ]]; then
    burp_err "Shortcut name / BURP_HOME must not contain single quotes"
    return 1
  fi

  out="$(powershell.exe -NoProfile -Command "
\$ErrorActionPreference = 'Stop'
\$desktop = [Environment]::GetFolderPath('Desktop')
\$lnk = Join-Path \$desktop '${SHORTCUT_NAME}.lnk'
\$burpHome = '${WIN_HOME}'
\$ws = New-Object -ComObject WScript.Shell
\$sc = \$ws.CreateShortcut(\$lnk)
\$sc.TargetPath = Join-Path \$burpHome 'burpsuite-hidden.vbs'
\$sc.WorkingDirectory = \$burpHome
\$sc.WindowStyle = 7
\$sc.Description = '${SHORTCUT_NAME}'
\$ico = Join-Path \$burpHome 'icon.ico'
if (Test-Path \$ico) { \$sc.IconLocation = \$ico + ',0' }
\$sc.Save()
Write-Output \$lnk
" 2>&1 | tr -d '\r')" || {
    burp_warn "PowerShell shortcut creation failed: $out"
    return 1
  }

  burp_ok "Desktop shortcut: ${SHORTCUT_NAME}.lnk → burpsuite-hidden.vbs"
}

# Write one .desktop file (target, launcher, icon). exe + GNOME trust flag.
_burp_write_desktop_file() {
  local target=$1 launcher=$2 icon=$3
  cat >"$target" <<EOF
[Desktop Entry]
Type=Application
Version=1.0
Name=Burp Suite Professional
Comment=Start Burp Suite (runs in background; ./burpsuite.sh status to check)
Exec=$launcher --gui
Icon=$icon
Terminal=false
Categories=Development;Security;Network;
StartupNotify=false
EOF
  chmod +x "$target"
  # GNOME (Desktop Icons NG) requires explicit trust; harmless elsewhere.
  if command -v gio >/dev/null 2>&1; then
    gio set "$target" metadata::trusted true 2>/dev/null || true
  fi
}

# Linux/macOS desktop entry → burpsuite.sh --gui (silent, errors pop a dialog).
# Writes BOTH the app-menu entry (~/.local/share/applications) and the actual
# Desktop folder (KDE/GNOME DING show files there as desktop icons).
write_desktop_launcher() {
  local appdir desktop_dir desktop launcher icon_png
  launcher="$WSL_HOME/burpsuite.sh"
  [[ -f "$launcher" ]] || {
    burp_warn "No unix launcher at $launcher — skip desktop entry"
    return 0
  }

  icon_png=""
  if [[ -f "$WSL_HOME/icon.ico" ]]; then
    icon_png="$WSL_HOME/icon.png"
    if [[ ! -f "$icon_png" ]]; then
      # IMv7 'magick' prefers ICO to PNG only when given a single frame.
      if command -v magick >/dev/null 2>&1; then
        magick "$WSL_HOME/icon.ico[-1]" -background none "PNG32:$icon_png" 2>/dev/null || rm -f "$icon_png"
      elif command -v convert >/dev/null 2>&1; then
        convert "$WSL_HOME/icon.ico[-1]" -background none "$icon_png" 2>/dev/null || rm -f "$icon_png"
      fi
      [[ -s "$icon_png" ]] || icon_png=""
    fi
  fi
  local icon="${icon_png:-${WSL_HOME}/icon.ico}"

  # 1) Application menu entry.
  appdir="$HOME/.local/share/applications"
  mkdir -p "$appdir"
  desktop="$appdir/BurpSuite.desktop"
  _burp_write_desktop_file "$desktop" "$launcher" "$icon"
  burp_ok "App menu entry: $desktop"
  if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "$appdir" 2>/dev/null || true
  fi

  # 2) Actual Desktop folder (KDE desktop icons / GNOME DING).
  desktop_dir="$(xdg-user-dir DESKTOP 2>/dev/null || printf '%s/Desktop' "$HOME")"
  if [[ -n "$desktop_dir" && "$desktop_dir" != "$HOME" && "$desktop_dir" != "$appdir" ]]; then
    mkdir -p "$desktop_dir"
    desktop="$desktop_dir/BurpSuite.desktop"
    _burp_write_desktop_file "$desktop" "$launcher" "$icon"
    burp_ok "Desktop icon: $desktop"
  fi
}

persist_local_env() {
  local stored home_val
  if [[ ! -f "$LOCAL_ENV" ]]; then
    mkdir -p "$(dirname "$LOCAL_ENV")"
    if [[ -f "$ROOT/config/local.env.example" ]]; then
      cp "$ROOT/config/local.env.example" "$LOCAL_ENV"
    else
      printf '# Machine-local overrides\n' >"$LOCAL_ENV"
    fi
  fi
  # Forward slashes for Windows paths so bash source does not treat \ as escapes
  if [[ "$WIN_HOME" =~ ^[A-Za-z]: ]]; then
    home_val="${WIN_HOME//\\//}"
  else
    home_val="$WIN_HOME"
  fi
  burp_env_file_set "$LOCAL_ENV" BURP_HOME "$home_val"
  stored="$(burp_env_file_get "$LOCAL_ENV" BURP_HOME)"
  [[ "$stored" == "$home_val" ]] || {
    burp_err "Failed to persist BURP_HOME in $LOCAL_ENV"
    return 1
  }
  burp_ok "BURP_HOME=$home_val → $LOCAL_ENV"
}
