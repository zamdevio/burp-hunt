#!/usr/bin/env bash
# Build a portable zip of this repo for sharing (default: no private hunts).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/repo.sh
source "$ROOT/scripts/lib/repo.sh"
export BURP_REPO_ROOT="$(burp_export_repo_root)"
# shellcheck source=setup/lib.sh
source "$ROOT/scripts/setup/lib.sh"
# shellcheck source=lib/help.sh
source "$ROOT/scripts/lib/help.sh"

usage() {
  cat <<'EOF'
share.sh — portable zip of this Burp MCP / setup repo (safe defaults)

Usage:
  ./scripts/share.sh [options]

Name: "share" (not zipper) — intent is a shareable snapshot, not a generic archive tool.

Default archive (safe to give someone else):
  • Repo core: core/, scripts/, config/*.example, maintainer/, .cursor/,
    requirements.txt, README, .gitignore, …
  • projects/README.md + projects/_template/  (clean skeleton)
  • Excludes: real hunts under projects/, config/local.env, .venv/,
    staging burpsuite*.jar, loader dist/, __pycache__, .git,
    maintainer/temp/ (local scratch)

Hunt projects are OFF by default (no --exclude-projects flag).
Use --include-projects and/or --project NAME to add them.

Options:
  -o, --output PATH       Output .zip path (default: ./BurpSuite-share.zip)
                          Fixed name — overwrites on each run (gitignored).
  --include-projects      Include every hunt under projects/ (not _template)
  --project NAME          Include only this hunt (repeatable). Can combine
                          with --include-projects (union).
  --include-local         With hunt projects: also pack sessions/, logs/**
                          (run evidence), codebase/, secrets.env, *.local
                          — SENSITIVE; confirm unless -y. Note: reports/*.md
                          are included whenever a hunt is packed (findings).
  --include-staging       Include all platforms/staging/burp/*.jar (large)
  --include-staging-latest
                          Include only the newest staged burpsuite*.jar
  --with-git              Include .git/ (history + remotes — review first)
  --dry-run               List what would be packed; do not write a zip
  -y, --yes               Skip confirmations (needed for --include-local
                          without a TTY)
  -h, --help              This help

Notes:
  • _template is always included (leading _ = meta skeleton, not a hunt).
  • projects/ACTIVE.md is never packed (private hunt inventory).
  • maintainer/temp/ is never packed (local scratch).
  • Prefer --project NAME over --include-projects when sharing with a peer.
  • Default zip is gitignored; re-run share.sh anytime (repo history is the source of truth).

Examples:
  ./scripts/share.sh --dry-run
  ./scripts/share.sh
  ./scripts/share.sh -o ~/Desktop/BurpSuite-share.zip
  ./scripts/share.sh --project mytarget
  ./scripts/share.sh --include-projects --include-local -y   # careful
  ./scripts/share.sh --include-staging-latest

Recipient quick start:
  unzip BurpSuite-share.zip && cd <extracted> && ./scripts/setup/setup.sh
  cp -a projects/_template projects/mytarget
  # edit policy.yml / secrets.env; open that folder in Cursor
EOF
}

OUT=""
DRY_RUN=0
AUTO_YES=0
INCLUDE_PROJECTS=0
INCLUDE_LOCAL=0
INCLUDE_STAGING=0
INCLUDE_STAGING_LATEST=0
WITH_GIT=0
declare -a PROJECT_NAMES=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help|help) usage; exit 0 ;;
    -o|--output)
      shift
      [[ $# -gt 0 ]] || { burp_err "--output needs a path"; exit 2; }
      OUT=$1
      ;;
    --include-projects) INCLUDE_PROJECTS=1 ;;
    --project)
      shift
      [[ $# -gt 0 ]] || { burp_err "--project needs a name"; exit 2; }
      PROJECT_NAMES+=("$1")
      ;;
    --include-local) INCLUDE_LOCAL=1 ;;
    --include-staging) INCLUDE_STAGING=1 ;;
    --include-staging-latest) INCLUDE_STAGING_LATEST=1 ;;
    --with-git) WITH_GIT=1 ;;
    --dry-run) DRY_RUN=1 ;;
    -y|--yes) AUTO_YES=1 ;;
    *)
      burp_err "Unknown option: $1"
      usage >&2
      exit 2
      ;;
  esac
  shift
done

if [[ "$INCLUDE_STAGING" -eq 1 && "$INCLUDE_STAGING_LATEST" -eq 1 ]]; then
  burp_err "Use either --include-staging or --include-staging-latest, not both"
  exit 2
fi

if ! command -v zip >/dev/null 2>&1; then
  burp_err "zip required (e.g. sudo apt install zip)"
  exit 1
fi

STAGE_DIR="$ROOT/scripts/setup/platforms/staging/burp"
if [[ -z "$OUT" ]]; then
  OUT="$ROOT/BurpSuite-share.zip"
fi
# Resolve output to absolute
if [[ "$OUT" != /* ]]; then
  OUT="$(pwd)/$OUT"
fi

is_meta_project() {
  local name=$1
  [[ "$name" == "_template" || "$name" == "README.md" ]]
}

list_hunt_dirs() {
  local d name
  shopt -s nullglob
  for d in "$ROOT/projects"/*/; do
    name="$(basename "$d")"
    is_meta_project "$name" && continue
    printf '%s\n' "$name"
  done
  shopt -u nullglob
}

# Build set of hunt project names to include
declare -A INCLUDE_HUNT=()
if [[ "$INCLUDE_PROJECTS" -eq 1 ]]; then
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    INCLUDE_HUNT["$name"]=1
  done < <(list_hunt_dirs)
fi
for name in "${PROJECT_NAMES[@]+"${PROJECT_NAMES[@]}"}"; do
  if [[ ! -d "$ROOT/projects/$name" ]]; then
    burp_err "Unknown project: $name (expected projects/$name/)"
    exit 2
  fi
  if is_meta_project "$name"; then
    burp_err "_template is always included; do not pass --project _template"
    exit 2
  fi
  INCLUDE_HUNT["$name"]=1
done

if [[ "$INCLUDE_LOCAL" -eq 1 && ${#INCLUDE_HUNT[@]} -eq 0 ]]; then
  burp_warn "--include-local has no effect without --include-projects / --project"
fi

if [[ "$INCLUDE_LOCAL" -eq 1 ]]; then
  burp_warn "--include-local packs sessions/, logs/, codebase/, secrets.env (credentials + evidence)"
  if [[ "$AUTO_YES" -ne 1 ]]; then
    if [[ -t 0 ]]; then
      burp_confirm "Really include local/sensitive hunt artifacts" || {
        burp_info "Aborted"
        exit 0
      }
    else
      burp_err "No TTY — pass -y with --include-local"
      exit 1
    fi
  fi
fi

# Temporary file list for zip
LIST="$(mktemp)"
trap 'rm -f "$LIST"' EXIT

should_skip_path() {
  local rel=$1

  # Always skip
  case "$rel" in
    .git|./.git|.git/*|./.git/*)
      [[ "$WITH_GIT" -eq 1 ]] && return 1
      return 0
      ;;
    .venv|.venv/*|./.venv|./.venv/*) return 0 ;;
    config/local.env|./config/local.env) return 0 ;;
    */__pycache__|*/__pycache__/*|*.pyc) return 0 ;;
    scripts/setup/platforms/windows/loader/dist|\
    scripts/setup/platforms/windows/loader/dist/*|\
    ./scripts/setup/platforms/windows/loader/dist|\
    ./scripts/setup/platforms/windows/loader/dist/*) return 0 ;;
    scripts/setup/platforms/windows/loader/.burp.config.ini|\
    ./scripts/setup/platforms/windows/loader/.burp.config.ini) return 0 ;;
    maintainer/temp|./maintainer/temp|maintainer/temp/*|./maintainer/temp/*)
      # Entire temp tree is local scratch — never share
      return 0
      ;;
    BurpSuite-share.zip|./BurpSuite-share.zip) return 0 ;;
    BurpSuite-share-*.zip|./BurpSuite-share-*.zip) return 0 ;;
    git-diagnostics-*.zip|./git-diagnostics-*.zip) return 0 ;;
    *.zip|*.ZIP)
      # Never nest share/diagnostic zips inside a new share
      return 0
      ;;
  esac

  # Staging jars
  if [[ "$rel" == scripts/setup/platforms/staging/burp/*.jar || \
        "$rel" == ./scripts/setup/platforms/staging/burp/*.jar ]]; then
    [[ "$INCLUDE_STAGING" -eq 1 ]] && return 1
    return 0
  fi
  if [[ "$rel" == scripts/setup/platforms/staging/burp/.burp-jar* || \
        "$rel" == ./scripts/setup/platforms/staging/burp/.burp-jar* ]]; then
    return 0
  fi

  # Real hunt projects: skip unless selected
  if [[ "$rel" =~ ^\.?/projects/([^/]+)(/.*)?$ ]]; then
    local pname="${BASH_REMATCH[1]}"
    local rest="${BASH_REMATCH[2]:-}"
    # Private inventory — never share (even with --include-projects)
    if [[ "$pname" == "ACTIVE.md" ]]; then
      return 0
    fi
    if [[ "$pname" == "_template" || "$pname" == "README.md" ]]; then
      return 1
    fi
    if [[ -z "${INCLUDE_HUNT[$pname]:-}" ]]; then
      return 0
    fi
    # Selected hunt — skip local-only unless --include-local
    if [[ "$INCLUDE_LOCAL" -ne 1 ]]; then
      case "$rest" in
        /sessions|/sessions/*) return 0 ;;
        /codebase|/codebase/*) return 0 ;;
        /config/secrets.env) return 0 ;;
        /config/*.local) return 0 ;;
        /logs)
          return 1
          ;;
        /logs/README.md) return 1 ;;
        /logs/*)
          [[ "$rest" == /logs/README.md ]] && return 1
          return 0
          ;;
      esac
    fi
    return 1
  fi

  return 1
}

# Collect relative paths (from repo root)
cd "$ROOT"
while IFS= read -r -d '' f; do
  rel="${f#./}"
  [[ -z "$rel" || "$rel" == "." ]] && continue
  if should_skip_path "$rel" || should_skip_path "./$rel"; then
    continue
  fi
  # Directory entries: zip stores files; skip pure dirs (zip adds parents)
  [[ -d "$rel" && ! -L "$rel" ]] && continue
  printf '%s\n' "$rel" >>"$LIST"
done < <(find . -print0)

# Staging latest: add one jar explicitly if requested
if [[ "$INCLUDE_STAGING_LATEST" -eq 1 ]]; then
  shopt -s nullglob
  jars=("$STAGE_DIR"/burpsuite*.jar)
  shopt -u nullglob
  if [[ ${#jars[@]} -eq 0 ]]; then
    burp_warn "No staged jars under $STAGE_DIR — skipping --include-staging-latest"
  else
    mapfile -t sorted < <(printf '%s\n' "${jars[@]}" | sort -V)
    latest="${sorted[-1]}"
    rel="${latest#"$ROOT"/}"
    if ! grep -qxF "$rel" "$LIST" 2>/dev/null; then
      printf '%s\n' "$rel" >>"$LIST"
    fi
    burp_info "Staging latest jar: $(basename "$latest")"
  fi
fi

# Sort + unique
sort -u "$LIST" -o "$LIST"
count="$(wc -l <"$LIST" | tr -d ' ')"

echo
burp_info "Share preview ($count file(s))"
burp_info "  output: $OUT"
printf '  hunts:  '
if [[ ${#INCLUDE_HUNT[@]} -eq 0 ]]; then
  printf '(none — _template only)\n'
else
  printf '%s\n' "${!INCLUDE_HUNT[*]}"
fi
printf '  local artifacts: %s\n' "$([[ "$INCLUDE_LOCAL" -eq 1 ]] && echo yes || echo no)"
printf '  staging jars:    '
if [[ "$INCLUDE_STAGING" -eq 1 ]]; then
  echo all
elif [[ "$INCLUDE_STAGING_LATEST" -eq 1 ]]; then
  echo latest-only
else
  echo none
fi
printf '  .git:            %s\n' "$([[ "$WITH_GIT" -eq 1 ]] && echo yes || echo no)"
echo

if [[ "$DRY_RUN" -eq 1 ]]; then
  burp_info "Sample paths (first 40):"
  head -40 "$LIST" | sed 's/^/  /'
  if [[ "$count" -gt 40 ]]; then
    burp_info "  … ($((count - 40)) more)"
  fi
  burp_info "Dry run — no zip written"
  exit 0
fi

if [[ -f "$OUT" ]]; then
  if [[ "$AUTO_YES" -eq 1 ]]; then
    rm -f "$OUT"
  elif [[ -t 0 ]] && burp_confirm "Overwrite $OUT"; then
    rm -f "$OUT"
  else
    burp_err "Refusing to overwrite $OUT (pass -y or remove it)"
    exit 1
  fi
fi

burp_info "Writing zip…"
# zip from repo root; -@ reads file list from stdin
zip -q -@ "$OUT" <"$LIST"
bytes="$(wc -c <"$OUT" | tr -d ' ')"
burp_ok "Wrote $OUT ($(burp_file_size "$OUT" 2>/dev/null || echo "${bytes} B"))"
burp_info "Recipient: unzip, run ./scripts/setup/setup.sh, copy projects/_template → projects/<target>"
