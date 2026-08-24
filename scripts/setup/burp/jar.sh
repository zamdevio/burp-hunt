#!/usr/bin/env bash
# Stage burpsuite*.jar (download or local) and copy → Burp home.
# shellcheck shell=bash

# Optional curl -b from BURP_JAR_COOKIE / BURP_JAR_COOKIE_FILE.
_burp_curl_cookie_args() {
  if [[ -n "${BURP_JAR_COOKIE_FILE:-}" && -f "${BURP_JAR_COOKIE_FILE}" ]]; then
    printf '%s\n' -b "${BURP_JAR_COOKIE_FILE}"
  elif [[ -n "${BURP_JAR_COOKIE:-}" ]]; then
    printf '%s\n' -b "${BURP_JAR_COOKIE}"
  fi
}

# True if file looks like HTML, not a jar.
_burp_file_looks_html() {
  local f=$1 head
  head="$(head -c 256 "$f" 2>/dev/null | tr -d '\0' || true)"
  [[ "$head" == *"<!DOCTYPE"* || "$head" == *"<!doctype"* || "$head" == *"<html"* || "$head" == *"<HTML"* ]]
}

# Print how to get a Desktop JAR when the automated download fails.
burp_print_jar_download_help() {
  local ver=${1:-} stage=${2:-$STAGING_DIR} page="" url=""
  page="$(burp_resolve_latest_pro_release_page "$ver" 2>/dev/null || true)"
  [[ -z "$page" ]] && page="$BURP_JAR_RELEASES_WEB"
  if [[ -n "$ver" ]]; then
    url="${BURP_JAR_DOWNLOAD_URL}&version=${ver}"
  else
    url="$BURP_JAR_DOWNLOAD_URL"
  fi

  burp_err "Could not download a valid Burp Desktop JAR from PortSwigger"
  burp_info "Browser: $page → JAR, or:"
  burp_info "  $url"
  if [[ -n "$ver" ]]; then
    burp_info "Save as $stage/burpsuite_pro_v${ver}.jar (or burpsuite_desktop_v${ver}.jar), then:"
  else
    burp_info "Save under $stage/, then:"
  fi
  burp_info "  ./scripts/setup/burp/main.sh --force -y"
}

# Download one URL into tmp; validate size + reject HTML; mv to dest.
_burp_download_jar_url() {
  local url=$1 dest=$2
  local tmp stage bytes meta ctype code final
  local -a cookie_args=()
  stage="$(dirname "$dest")"
  mkdir -p "$stage"
  tmp="$(mktemp "$stage/.burp-jar.XXXXXX")"
  meta="$(mktemp "$stage/.burp-jar-meta.XXXXXX")"

  mapfile -t cookie_args < <(_burp_curl_cookie_args)

  burp_info "Downloading → $(basename "$dest")"
  burp_info "  $url"
  if [[ ${#cookie_args[@]} -gt 0 ]]; then
    burp_info "  using BURP_JAR_COOKIE*"
  fi
  if ! command -v curl >/dev/null 2>&1; then
    rm -f "$tmp" "$meta"
    burp_err "curl required to fetch the jar"
    return 1
  fi

  # Do not use -f: bad redirects may still return HTTP 200 HTML.
  if ! curl -L --retry 2 --retry-delay 2 --connect-timeout 30 \
    -A "Mozilla/5.0 (compatible; BurpSuite-setup/1.0)" \
    "${cookie_args[@]}" \
    -o "$tmp" --progress-bar \
    -w '%{http_code}\t%{content_type}\t%{url_effective}\n' \
    "$url" >"$meta"; then
    rm -f "$tmp" "$meta"
    burp_warn "Download failed: $url"
    return 1
  fi

  IFS=$'\t' read -r code ctype final <"$meta" || true
  rm -f "$meta"
  bytes="$(wc -c <"$tmp" | tr -d ' ')"

  if _burp_file_looks_html "$tmp" || [[ "${ctype:-}" == text/html* ]]; then
    rm -f "$tmp"
    burp_warn "Got HTML instead of a jar (http=${code:-?} final=${final:-?} size=${bytes})"
    return 1
  fi

  # JAR/ZIP magic
  if [[ "$(head -c 2 "$tmp")" != "PK" ]]; then
    rm -f "$tmp"
    burp_warn "Downloaded body is not a ZIP/JAR (missing PK magic)"
    return 1
  fi

  if [[ "$bytes" -lt "$BURP_JAR_MIN_BYTES" ]]; then
    rm -f "$tmp"
    burp_warn "Downloaded body too small (${bytes} bytes; need ≥ ${BURP_JAR_MIN_BYTES}) — not a Desktop jar"
    return 1
  fi

  mv -f "$tmp" "$dest"
  burp_ok "Staged $(basename "$dest") ($(burp_file_mib "$dest"))"
}

# Resolve latest Stable Desktop Pro JAR version from PortSwigger releases JSON.
# Prints version like 2026.7.2; empty on failure.
burp_resolve_latest_pro_version() {
  if ! command -v python3 >/dev/null 2>&1; then
    return 1
  fi
  local api="${BURP_JAR_RELEASES_API}"
  BURP_JAR_RELEASES_API="$api" python3 - <<'PY'
import json, os, urllib.request
url = os.environ.get("BURP_JAR_RELEASES_API", "https://portswigger.net/burp/releases/data?pageSize=15")
try:
    with urllib.request.urlopen(url, timeout=20) as r:
        data = json.load(r)
except Exception:
    raise SystemExit(1)
for row in data.get("ResultSet", {}).get("Results", []):
    cats = row.get("categories") or []
    if "Desktop" not in cats:
        continue
    for b in row.get("builds") or []:
        if b.get("BuildCategoryPlatform") == "Jar":
            ver = b.get("Version") or row.get("version") or ""
            if ver:
                print(ver)
                raise SystemExit(0)
raise SystemExit(1)
PY
}

# Release notes page for a version (or latest Desktop). Prints absolute URL.
burp_resolve_latest_pro_release_page() {
  local want_ver=${1:-}
  if ! command -v python3 >/dev/null 2>&1; then
    return 1
  fi
  WANT_VER="$want_ver" BURP_JAR_RELEASES_API="$BURP_JAR_RELEASES_API" python3 - <<'PY'
import json, os, urllib.request
want = os.environ.get("WANT_VER", "").strip()
url = os.environ.get("BURP_JAR_RELEASES_API", "https://portswigger.net/burp/releases/data?pageSize=15")
try:
    with urllib.request.urlopen(url, timeout=20) as r:
        data = json.load(r)
except Exception:
    raise SystemExit(1)
for row in data.get("ResultSet", {}).get("Results", []):
    cats = row.get("categories") or []
    if "Desktop" not in cats:
        continue
    ver = row.get("version") or ""
    has_jar = any(b.get("BuildCategoryPlatform") == "Jar" for b in (row.get("builds") or []))
    if not has_jar:
        continue
    if want and ver != want:
        continue
    path = row.get("url") or ""
    if path.startswith("/"):
        print("https://portswigger.net" + path)
    elif path.startswith("http"):
        print(path)
    else:
        print("https://portswigger.net/burp/releases")
    raise SystemExit(0)
raise SystemExit(1)
PY
}

# Drop sibling burpsuite*.jar under staging, keep one basename.
# Asks [y/N] (default N). Does not auto-yes with -y — use ./scripts/clean.sh --include-staging.
prune_other_staged_jars() {
  local keep=$1 f base
  local -a others=()
  keep="$(basename "$keep")"
  shopt -s nullglob
  for f in "$STAGING_DIR"/burpsuite*.jar; do
    base="$(basename "$f")"
    [[ "$base" == "$keep" ]] && continue
    others+=("$f")
  done
  shopt -u nullglob
  if [[ ${#others[@]} -eq 0 ]]; then
    return 0
  fi

  burp_info "Older jars in staging (${#others[@]}), keeping $keep:"
  for f in "${others[@]}"; do
    printf '  • %s (%s)\n' "$(basename "$f")" "$(burp_file_size "$f" 2>/dev/null || echo "?")"
  done

  if [[ ! -t 0 ]]; then
    burp_info "No TTY — leaving older staged jars (./scripts/clean.sh --include-staging)"
    return 0
  fi
  if ! burp_confirm "Remove older staged jars"; then
    burp_info "Keeping older staged jars"
    return 0
  fi
  for f in "${others[@]}"; do
    rm -f "$f"
    burp_ok "Removed staged: $(basename "$f")"
  done
}

# Fetch latest Desktop JAR from PortSwigger into platforms/staging/burp/.
# Skip if a staged jar already exists unless FORCE=1.
fetch_staged_jar() {
  local stage="$STAGING_DIR"
  local ver="" dest url

  if [[ "$FORCE" -ne 1 ]] && list_staged_jars >/dev/null; then
    local existing
    existing="$(list_staged_jars | tail -1)"
    burp_info "Staging already has $(basename "$existing") (pass --force to re-download latest)"
    return 0
  fi

  ver="$(burp_resolve_latest_pro_version 2>/dev/null || true)"
  if [[ -z "$ver" ]]; then
    burp_err "Could not resolve latest Desktop JAR version from PortSwigger"
    burp_info "Check network / $BURP_JAR_RELEASES_API"
    return 1
  fi

  dest="$stage/burpsuite_pro_v${ver}.jar"
  url="${BURP_JAR_DOWNLOAD_URL}&version=${ver}"

  if [[ "$FORCE" -ne 1 && -f "$dest" ]] && burp_file_nonempty "$dest"; then
    burp_info "Staging already has $(basename "$dest")"
    prune_other_staged_jars "$dest"
    return 0
  fi

  if ! burp_require_yes "Download Burp Desktop $ver from PortSwigger into $stage/? (~hundreds of MiB)"; then
    burp_info "Aborted"
    return 1
  fi

  burp_info "Latest Desktop JAR from PortSwigger: $ver"
  if ! _burp_download_jar_url "$url" "$dest"; then
    burp_print_jar_download_help "$ver" "$stage"
    return 1
  fi
  prune_other_staged_jars "$dest"
  return 0
}

# List non-empty burpsuite*.jar paths under staging (newest last via sort -V).
list_staged_jars() {
  local stage="$STAGING_DIR"
  local f
  shopt -s nullglob
  local candidates=("$stage"/burpsuite_pro*.jar "$stage"/burpsuite*.jar)
  shopt -u nullglob
  # Dedupe (pro* also matches burpsuite*)
  local -A seen=()
  local unique=()
  for f in "${candidates[@]}"; do
    [[ -n "${seen[$f]:-}" ]] && continue
    seen[$f]=1
    burp_file_nonempty "$f" || continue
    unique+=("$f")
  done
  if [[ ${#unique[@]} -eq 0 ]]; then
    return 1
  fi
  printf '%s\n' "${unique[@]}" | sort -V
}

# Interactive pick when multiple staged jars. Echoes chosen path.
pick_staged_jar() {
  local -a jars=()
  local i choice
  mapfile -t jars < <(list_staged_jars) || true
  if [[ ${#jars[@]} -eq 0 ]]; then
    return 1
  fi
  if [[ ${#jars[@]} -eq 1 ]]; then
    printf '%s' "${jars[0]}"
    return 0
  fi

  if [[ "$ASSUME_YES" -eq 1 ]]; then
    # Non-interactive: newest (last after sort -V)
    burp_info "Multiple staged jars — auto-picked newest: $(basename "${jars[-1]}")" >&2
    printf '%s' "${jars[-1]}"
    return 0
  fi

  if [[ ! -t 0 ]]; then
    burp_err "Multiple jars in $STAGING_DIR and no TTY — pass -y to auto-pick newest, or leave one jar"
    return 1
  fi

  # UI must go to stderr — caller captures stdout as the chosen path.
  burp_info "Multiple jars in scripts/setup/platforms/staging/burp/ — pick one:" >&2
  for i in "${!jars[@]}"; do
    local sz
    sz="$(burp_file_mib "${jars[$i]}" 2>/dev/null || echo "?")"
    printf '  [%d] %s (%s)\n' "$((i + 1))" "$(basename "${jars[$i]}")" "$sz" >&2
  done
  while true; do
    printf 'Choice [1-%d] (or q to abort): ' "${#jars[@]}" >&2
    read -r choice || return 1
    case "$choice" in
      q|Q|quit|abort) burp_info "Aborted" >&2; return 1 ;;
    esac
    if [[ "$choice" =~ ^[0-9]+$ ]] && ((choice >= 1 && choice <= ${#jars[@]})); then
      printf '%s' "${jars[$((choice - 1))]}"
      return 0
    fi
    burp_warn "Enter a number 1–${#jars[@]} (or q to abort)" >&2
  done
}

# Keep a single Burp jar in home; pin JAR_BASE to that basename.
prune_other_home_jars() {
  local keep=$1 f base
  keep="$(basename "$keep")"
  shopt -s nullglob
  for f in "$WSL_HOME"/burpsuite*.jar; do
    base="$(basename "$f")"
    [[ "$base" == "$keep" ]] && continue
    rm -f "$f"
    burp_info "Removed other Burp jar from home: $base"
  done
  shopt -u nullglob
  JAR_BASE="$keep"
}

# Copy selected staged jar into Burp home when needed.
ensure_staged_jar() {
  local stage="$STAGING_DIR"
  local src dst latest=""

  # --force: pull latest from PortSwigger when home is missing that version
  if [[ "$FORCE" -eq 1 ]]; then
    latest="$(burp_resolve_latest_pro_version 2>/dev/null || true)"
    if [[ -n "$latest" ]]; then
      local want="burpsuite_pro_v${latest}.jar"
      if [[ -f "$WSL_HOME/$want" ]] && burp_file_nonempty "$WSL_HOME/$want"; then
        burp_info "Burp home already has latest ($want)"
        prune_other_home_jars "$want"
        return 0
      fi
      if [[ ! -f "$stage/$want" ]] || ! burp_file_nonempty "$stage/$want"; then
        burp_info "Force: staging needs latest Desktop JAR ($latest)"
        if ! fetch_staged_jar; then
          if [[ -n "$JAR_BASE" ]] && burp_file_nonempty "$WSL_HOME/$JAR_BASE"; then
            burp_warn "Keeping existing home jar ($JAR_BASE) — upgrade skipped (download failed or aborted)"
            return 0
          fi
          return 1
        fi
      fi
    else
      burp_warn "Could not resolve latest version — will use staging / home jars as-is"
    fi
  elif [[ -n "$JAR_BASE" ]]; then
    # Home already has a jar and not forcing — keep it
    if burp_file_nonempty "$WSL_HOME/$JAR_BASE"; then
      burp_info "Burp home already has $JAR_BASE (pass --force to replace with latest from PortSwigger)"
      return 0
    fi
  fi

  if ! list_staged_jars >/dev/null; then
    if [[ "$FORCE" -ne 1 && -n "$JAR_BASE" ]] && burp_file_nonempty "$WSL_HOME/$JAR_BASE"; then
      return 0
    fi
    if [[ -n "$EXE_BASE" ]]; then
      return 0
    fi
    burp_info "No staged jar — fetching latest from PortSwigger into $stage"
    if ! fetch_staged_jar; then
      burp_err "No burpsuite*.jar in staging or Burp home"
      burp_info "Add a jar under: $stage"
      burp_info "Or: ./scripts/setup/burp/main.sh --fetch-jar -y"
      burp_info "Or place one in Burp home: $WIN_HOME"
      return 1
    fi
    if ! list_staged_jars >/dev/null; then
      burp_err "Fetch reported ok but no burpsuite*.jar under $stage"
      return 1
    fi
  fi

  src="$(pick_staged_jar)" || return 1
  dst="$WSL_HOME/$(basename "$src")"

  mkdir -p "$WSL_HOME"
  if [[ -f "$dst" && "$FORCE" -ne 1 ]] && burp_file_nonempty "$dst"; then
    if [[ "$(basename "$src")" == "$(basename "$dst")" ]]; then
      # Same name already present
      if cmp -s "$src" "$dst" 2>/dev/null; then
        burp_info "Staging jar already matches $dst"
        prune_other_home_jars "$dst"
        return 0
      fi
    fi
  fi

  burp_info "Copying $(basename "$src") → $WSL_HOME/"
  cp -f "$src" "$dst"
  burp_file_nonempty "$dst" || {
    burp_err "Copy failed or empty: $dst"
    return 1
  }
  # Size sanity vs source
  local sb db
  sb="$(wc -c <"$src" | tr -d ' ')"
  db="$(wc -c <"$dst" | tr -d ' ')"
  if [[ "$sb" != "$db" ]]; then
    burp_err "Copy size mismatch (src=$sb dst=$db)"
    return 1
  fi
  burp_ok "Installed $(basename "$dst") ($(burp_file_size "$dst")) from staging"
  # Drop sibling burpsuite*.jar so inventory/bat track the jar we just chose
  prune_other_home_jars "$dst"
}
