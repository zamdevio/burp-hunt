#!/usr/bin/env bash
# Resolve Burp home, jar/exe/java, inventory.
# shellcheck shell=bash

normalize_home_input() {
  local raw=$1
  if [[ "$raw" =~ ^/mnt/[a-zA-Z]/ ]]; then
    WSL_HOME="$(cd "$raw" 2>/dev/null && pwd || printf '%s' "$raw")"
    WIN_HOME="$(burp_wsl_to_win "$WSL_HOME")" || {
      burp_err "Could not convert WSL path to Windows: $raw"
      return 1
    }
  elif [[ "$raw" =~ ^[A-Za-z]: ]]; then
    # Reject mangled paths like C:UsersACERBurpSuite (bash ate backslashes on source)
    if [[ "$raw" != *"/"* && "$raw" != *"\\"* ]]; then
      burp_err "BURP_HOME looks mangled (no slashes): $raw"
      burp_err "Use forward slashes in config/local.env, e.g. BURP_HOME=C:/Users/you/BurpSuite"
      return 1
    fi
    WIN_HOME="${raw//\//\\}"
    WSL_HOME="$(burp_win_to_wsl "$WIN_HOME")"
  else
    if [[ -d "$raw" || -e "$raw" ]]; then
      WSL_HOME="$(cd "$raw" && pwd)"
      WIN_HOME="$(burp_wsl_to_win "$WSL_HOME")" || {
        burp_err "Path must be under /mnt/<drive>/ for Windows Burp home: $raw"
        return 1
      }
    else
      burp_err "Burp home not found: $raw"
      return 1
    fi
  fi
}

# Raw default Burp home candidate (display form): %USERPROFILE%\BurpSuite on
# WSL/Windows, $HOME/BurpSuite on native macOS/Linux.
_burp_default_home_raw() {
  local plat profile
  plat="$(burp_host_platform)"
  if [[ "$plat" == "wsl" || "$plat" == "windows" ]]; then
    profile="$(burp_win_userprofile)" || {
      burp_err "Cannot detect Windows USERPROFILE (need powershell.exe / WSL)"
      return 1
    }
    printf '%s\\BurpSuite' "$profile"
  else
    printf '%s/BurpSuite' "${HOME}"
  fi
  return 0
}

# Normalize a raw home string (unix path, /mnt/..., or C:\...) to POSIX form,
# resolving to the physical path when it exists (symlink-safe).
_burp_home_raw_to_unix() {
  local raw=$1 u
  if [[ "$raw" =~ ^[A-Za-z]: ]]; then
    u="$(burp_win_to_wsl "$raw")"
  elif [[ "$raw" =~ ^/mnt/[a-zA-Z]/ ]]; then
    u="$raw"
  else
    u="$raw"
  fi
  if [[ -d "$u" || -e "$u" ]]; then
    (cd "$u" 2>/dev/null && pwd) || printf '%s' "$u"
  else
    printf '%s' "$u"
  fi
}

# True if the POSIX home path is the repo root — runtime files (jar, loader,
# runners, icon) would land directly in the tracked repo tree.
burp_home_collides_repo() {
  local home=$1 root=$2
  [[ -n "$home" && -n "$root" ]] || return 1
  [[ "${home%/}" == "${root%/}" ]]
}

# True if the POSIX home path is strictly inside the repo tree.
burp_home_inside_repo() {
  local home=$1 root=$2
  [[ -n "$home" && -n "$root" ]] || return 1
  home="${home%/}"; root="${root%/}"
  [[ "$home" != "$root" && "$home" == "$root/"* ]]
}

# Offer the gitignored subdir fix when an explicit BURP_HOME collides (install
# mode, interactive only). Sets BURP_HOME_CHOICE on accept.
burp_home_offer_app() {
  local offer="${ROOT%/}/${BURP_HOME_SUBDIR}"
  if burp_confirm "Use ${offer} instead as BURP_HOME?"; then
    BURP_HOME_CHOICE="$offer"
    return 0
  fi
  return 1
}

# Decide where Burp runtime files go when the default home would collide with
# the repo (e.g. repo cloned to ~/BurpSuite). Runs once in install mode before
# discover(); --check stays read-only and never prompts.
#   -y/--yes      → auto-use <default>/$BURP_HOME_SUBDIR (default: app/)
#   interactive   → prompt (app/ recommended, repo root, custom path)
#   no TTY, no -y → error with guidance
burp_resolve_home_choice() {
  local raw="" candidate_unix="" app_dir default_raw default_unix ans custom cu
  [[ "$DO_CHECK" -eq 0 ]] || return 0
  [[ -n "$BURP_HOME_CHOICE" ]] && return 0

  if [[ -n "$CLI_BURP_HOME" ]]; then
    raw="$CLI_BURP_HOME"
  elif [[ -n "${BURP_HOME:-}" ]]; then
    raw="$BURP_HOME"
  fi

  if [[ -n "$raw" ]]; then
    # Explicit --burp-home / BURP_HOME: always respected. Warn on collision.
    candidate_unix="$(_burp_home_raw_to_unix "$raw" 2>/dev/null || printf '%s' "$raw")"
    if burp_home_collides_repo "$candidate_unix" "$ROOT"; then
      burp_warn "BURP_HOME ($raw) is the repo directory — runtime files would land in the repo itself"
      burp_warn "Prefer BURP_HOME=${ROOT}/${BURP_HOME_SUBDIR} or a directory outside the repo"
      # Offer the app/ fix when interactive; a decline keeps the explicit path.
      if [[ -t 0 && "$ASSUME_YES" -eq 0 ]]; then
        burp_home_offer_app || true
      fi
    elif burp_home_inside_repo "$candidate_unix" "$ROOT"; then
      if [[ "$candidate_unix" != "${ROOT%/}/${BURP_HOME_SUBDIR}" ]]; then
        burp_warn "BURP_HOME ($raw) is inside the repo tree — prefer ${ROOT}/${BURP_HOME_SUBDIR} or a dir outside the repo"
      fi
    fi
    return 0
  fi

  # Implicit platform default; nothing to do unless it collides with the repo.
  default_raw="$(_burp_default_home_raw)" || return 1
  default_unix="$(_burp_home_raw_to_unix "$default_raw")" || return 1
  burp_home_collides_repo "$default_unix" "$ROOT" || return 0
  BURP_HOME_COLLIDES=1
  app_dir="${default_unix%/}/${BURP_HOME_SUBDIR}"

  if [[ "$ASSUME_YES" -eq 1 ]]; then
    BURP_HOME_CHOICE="$app_dir"
    burp_info "Default Burp home ($default_unix) is the repo dir → runtime files → ${BURP_HOME_CHOICE}"
    return 0
  fi
  if [[ ! -t 0 ]]; then
    burp_err "Default Burp home is the repo dir and no TTY — pass -y (auto ${BURP_HOME_SUBDIR}/) or set BURP_HOME/--burp-home"
    return 1
  fi

  printf '\nBurp home would be the repo directory (%s) — runtime files (jar, loader,\n' "${default_unix%/}"
  printf 'launcher, icon) would pollute the repo. Where should they go?\n'
  while true; do
    printf '  [1] %s   (recommended — outside the repo tree)\n' "$app_dir"
    printf '  [2] %s     (inside the repo — not recommended)\n' "${default_unix%/}"
    printf '  [3] custom path\n'
    read -r -p "Choice [1/2/3]: " ans || return 1
    case "$ans" in
      ''|1) BURP_HOME_CHOICE="$app_dir"; return 0 ;;
      2) BURP_HOME_CHOICE="${default_unix%/}"; return 0 ;;
      3)
        read -r -p "Burp home path: " custom || return 1
        [[ -n "$custom" ]] || { burp_err "Empty path"; continue; }
        cu="$(_burp_home_raw_to_unix "$custom" 2>/dev/null || printf '%s' "$custom")"
        if burp_home_collides_repo "$cu" "$ROOT" || burp_home_inside_repo "$cu" "$ROOT"; then
          burp_warn "Path is inside the repo — runtime files may land in tracked tree"
        fi
        BURP_HOME_CHOICE="$custom"
        return 0
        ;;
      *) burp_err "Pick 1, 2, or 3" ;;
    esac
  done
}

resolve_burp_home() {
  local raw plat
  plat="$(burp_host_platform)"
  HOST_PLATFORM="$plat"

  if [[ -n "$BURP_HOME_CHOICE" ]]; then
    raw="$BURP_HOME_CHOICE"
  elif [[ -n "$CLI_BURP_HOME" ]]; then
    raw="$CLI_BURP_HOME"
  elif [[ -n "${BURP_HOME:-}" ]]; then
    raw="$BURP_HOME"
  else
    raw="$(_burp_default_home_raw)" || return 1
  fi

  if [[ "$plat" == "macos" || "$plat" == "linux" ]]; then
    if [[ "$raw" =~ ^[A-Za-z]: ]]; then
      burp_err "On $plat, BURP_HOME should be a unix path (got: $raw)"
      return 1
    fi
    if [[ -d "$raw" || -e "$raw" ]]; then
      WSL_HOME="$(cd "$raw" && pwd)"
    else
      WSL_HOME="$raw"
    fi
    WIN_HOME="$WSL_HOME"
    return 0
  fi

  normalize_home_input "$raw"
}

find_jar_basename() {
  local dir=$1 best
  shopt -s nullglob
  local pros=("$dir"/burpsuite_pro*.jar)
  if [[ ${#pros[@]} -gt 0 ]]; then
    best="$(printf '%s\n' "${pros[@]}" | sort -V | tail -1)"
    shopt -u nullglob
    basename "$best"
    return 0
  fi
  local any=("$dir"/burpsuite*.jar)
  if [[ ${#any[@]} -gt 0 ]]; then
    best="$(printf '%s\n' "${any[@]}" | sort -V | tail -1)"
    shopt -u nullglob
    basename "$best"
    return 0
  fi
  shopt -u nullglob
  return 1
}

find_exe_basename() {
  local dir=$1 f
  shopt -s nullglob
  for f in "$dir"/BurpSuitePro.exe "$dir"/BurpSuiteCommunity.exe "$dir"/burpsuite*.exe; do
    if [[ -f "$f" ]]; then
      basename "$f"
      shopt -u nullglob
      return 0
    fi
  done
  shopt -u nullglob
  return 1
}

# Score a Windows java.exe path string (higher = better).
_score_win_java_path() {
  local p=$1 s=10
  [[ "$p" == *[Ee]clipse*[Aa]doptium* || "$p" == *[Tt]emurin* ]] && s=$((s + 30))
  if [[ "$p" == *jdk-21* || "$p" == *jdk.21* || "$p" == *\\21.* || "$p" == */21.* ]]; then
    s=$((s + 40))
  elif [[ "$p" == *jdk-17* || "$p" == *jdk.17* ]]; then
    s=$((s + 20))
  elif [[ "$p" == *jdk-25* || "$p" == *jdk.25* ]]; then
    s=$((s - 20))
  fi
  printf '%s' "$s"
}

# Reliable: scan /mnt/c/Program Files (does not need Windows PATH from WSL).
find_win_java_via_mnt() {
  local roots=() r f best="" best_score=-999999 score
  local pf="/mnt/c/Program Files"
  local pf86="/mnt/c/Program Files (x86)"

  [[ -n "${BURP_JAVA:-}" ]] && roots+=("$(burp_win_to_wsl "${BURP_JAVA}")")
  [[ -d "$pf/Eclipse Adoptium" ]] && roots+=("$pf/Eclipse Adoptium")
  [[ -d "$pf/Java" ]] && roots+=("$pf/Java")
  [[ -d "$pf/Microsoft" ]] && roots+=("$pf/Microsoft")
  [[ -d "$pf/Android/Android Studio/jbr" ]] && roots+=("$pf/Android/Android Studio/jbr")
  [[ -d "$pf86/Eclipse Adoptium" ]] && roots+=("$pf86/Eclipse Adoptium")

  for r in "${roots[@]}"; do
    [[ -e "$r" ]] || continue
    if [[ -f "$r" && "$(basename "$r")" == "java.exe" ]]; then
      score="$(_score_win_java_path "$r")"
      if ((score > best_score)); then
        best_score=$score
        best="$r"
      fi
      continue
    fi
    [[ -d "$r" ]] || continue
    while IFS= read -r -d '' f; do
      score="$(_score_win_java_path "$f")"
      if ((score > best_score)); then
        best_score=$score
        best="$f"
      fi
    done < <(find "$r" -maxdepth 4 -type f -name 'java.exe' -print0 2>/dev/null)
  done

  [[ -n "$best" ]] || return 1
  burp_wsl_to_win "$best"
}

# Optional PowerShell fallback (PATH often empty when launched from WSL).
find_win_java_via_powershell() {
  local out
  out="$(powershell.exe -NoProfile -Command '
$ErrorActionPreference = "SilentlyContinue"
$best = $null; $bestScore = -999999
function Consider([string]$p, [int]$base) {
  if (-not $p -or -not (Test-Path $p)) { return }
  $s = $base
  if ($p -match "Eclipse Adoptium|Temurin|adoptium") { $s += 30 }
  if ($p -match "jdk-21|jdk\.21") { $s += 40 }
  elseif ($p -match "jdk-17|jdk\.17") { $s += 20 }
  elseif ($p -match "jdk-25|jdk\.25") { $s -= 20 }
  if ($s -gt $script:bestScore) { $script:bestScore = $s; $script:best = $p }
}
if ($env:BURP_JAVA) { Consider $env:BURP_JAVA 80 }
if ($env:JAVA_HOME) { Consider (Join-Path $env:JAVA_HOME "bin\java.exe") 50 }
$cmd = Get-Command java -ErrorAction SilentlyContinue
if ($cmd) { Consider $cmd.Source 40 }
foreach ($root in @(
  "${env:ProgramFiles}\Eclipse Adoptium",
  "${env:ProgramFiles}\Java",
  "${env:ProgramFiles}\Microsoft"
)) {
  if (-not (Test-Path $root)) { continue }
  Get-ChildItem -Path $root -Directory -ErrorAction SilentlyContinue | ForEach-Object {
    Consider (Join-Path $_.FullName "bin\java.exe") 20
  }
}
if ($best) { $best } else { exit 1 }
' 2>/dev/null | tr -d '\r' | head -n1)" || return 1
  [[ -n "$out" ]] || return 1
  printf '%s' "$out"
}

find_win_java() {
  local out
  if [[ -n "${_JAVA_WIN_CACHE:-}" ]]; then
    printf '%s' "$_JAVA_WIN_CACHE"
    return 0
  fi
  if [[ -n "${BURP_JAVA:-}" ]]; then
    out="${BURP_JAVA}"
    _JAVA_WIN_CACHE="$out"
    printf '%s' "$out"
    return 0
  fi
  # Prefer filesystem scan — powershell.exe from WSL often has no java on PATH
  # even when PowerShell 7 / Windows Terminal does.
  if out="$(find_win_java_via_mnt)"; then
    _JAVA_WIN_CACHE="$out"
    printf '%s' "$out"
    return 0
  fi
  if out="$(find_win_java_via_powershell)"; then
    _JAVA_WIN_CACHE="$out"
    printf '%s' "$out"
    return 0
  fi
  return 1
}

# Local java on this host (macOS / Linux). Prefers major 21.
find_local_java() {
  local candidates=() c best="" best_score=-999999 major score d
  [[ -n "${JAVA_HOME:-}" && -x "${JAVA_HOME}/bin/java" ]] && candidates+=("${JAVA_HOME}/bin/java")
  if command -v java >/dev/null 2>&1; then
    candidates+=("$(command -v java)")
  fi
  for d in /usr/lib/jvm/java-21-openjdk-amd64/bin/java \
           /usr/lib/jvm/temurin-21-jdk-amd64/bin/java \
           /Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home/bin/java; do
    [[ -x "$d" ]] && candidates+=("$d")
  done
  for c in "${candidates[@]}"; do
    [[ -x "$c" || -f "$c" ]] || continue
    score=10
    major="$(burp_java_major "$c" 2>/dev/null || true)"
    if [[ "$major" == "21" ]]; then score=$((score + 50))
    elif [[ "$major" == "17" ]]; then score=$((score + 30))
    elif [[ -n "$major" ]] && ((major >= 22)); then score=$((score - 20))
    fi
    if ((score > best_score)); then
      best_score=$score
      best="$c"
    fi
  done
  [[ -n "$best" ]] || return 1
  printf '%s' "$best"
}

# Major version of launch java (Windows path via WSL mount, or local binary).
java_launch_major() {
  local bin=${1:-$JAVA_WIN} wsl
  [[ -n "$bin" ]] || return 1
  if [[ "$bin" =~ ^[A-Za-z]: ]]; then
    wsl="$(burp_win_to_wsl "$bin")"
    [[ -f "$wsl" ]] || return 1
    burp_java_major "$wsl"
  else
    burp_java_major "$bin"
  fi
}

win_java_major() {
  java_launch_major "$@"
}

discover() {
  resolve_burp_home || return 1
  HOST_PLATFORM="$(burp_host_platform)"
  JAR_BASE=""
  EXE_BASE=""
  if [[ -d "$WSL_HOME" ]]; then
    JAR_BASE="$(find_jar_basename "$WSL_HOME" || true)"
    EXE_BASE="$(find_exe_basename "$WSL_HOME" || true)"
  fi
  if burp_burp_on_windows; then
    JAVA_WIN="$(find_win_java || true)"
  else
    JAVA_WIN="$(find_local_java || true)"
  fi
}

print_inventory() {
  local jar_path size java_label major plat
  plat="${HOST_PLATFORM:-$(burp_host_platform)}"
  burp_info "Burp home inventory (host: $plat)"
  printf '  %-18s %s\n' "display home" "$WIN_HOME"
  printf '  %-18s %s\n' "fs home" "$WSL_HOME"
  if [[ -n "$JAR_BASE" ]]; then
    jar_path="$WSL_HOME/$JAR_BASE"
    size="$(burp_file_size "$jar_path" 2>/dev/null || echo "?")"
    printf '  %-18s %s (%s)\n' "jar" "$JAR_BASE" "$size"
  else
    printf '  %-18s %s\n' "jar" "(none)"
  fi
  printf '  %-18s %s\n' "exe" "${EXE_BASE:-"(none)"}"
  if [[ -n "$JAVA_WIN" ]]; then
    java_label="$JAVA_WIN"
    if major="$(java_launch_major "$JAVA_WIN" 2>/dev/null)"; then
      java_label="$JAVA_WIN (major $major)"
    fi
    printf '  %-18s %s\n' "java" "$java_label"
  else
    printf '  %-18s %s\n' "java" "(not found)"
  fi
  if burp_burp_on_windows; then
    printf '  %-18s %s\n' "bat" "$([[ -f "$WSL_HOME/burpsuite.bat" ]] && echo yes || echo no)"
    printf '  %-18s %s\n' "vbs" "$([[ -f "$WSL_HOME/burpsuite-hidden.vbs" ]] && echo yes || echo no)"
  else
    printf '  %-18s %s\n' "launcher" "$([[ -f "$WSL_HOME/burpsuite.sh" ]] && echo yes || echo no)"
  fi
  printf '  %-18s %s\n' "loader" "$([[ -f "$WSL_HOME/burploader.jar" ]] && echo yes || echo no)"
  printf '  %-18s %s\n' "icon.ico" "$([[ -f "$WSL_HOME/icon.ico" ]] && echo yes || echo no)"
}
