#!/usr/bin/env bash
# Remove regeneratable caches and optional hunt artifacts.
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
clean.sh — remove regeneratable caches and optional hunt artifacts

Usage:
  ./scripts/clean.sh [options]

Default (safe / always regeneratable):
  **/__pycache__/              Python bytecode
  projects/**/logs/burp-mcp/   MCP policy audit JSONL
  projects/**/logs/latest      Symlink to newest run
  maintainer/temp/*            Scratch (keeps README)

Opt-in regeneratables (--include-*):
  --include-venv       Repo .venv/ (re-create: ./scripts/setup/python.sh)
  --include-logs       projects/**/logs/<RUN_ID>/  (manifests + *.log)
  --include-captures   projects/**/logs/**/capture/  (raw bodies under local logs/)
  --include-codebase   projects/**/codebase/  (LFI/JS pulls; re-run lfi/pull)
  --include-sessions   projects/**/sessions/  (tokens; re-run auth/login)
  --include-staging    Old jars under scripts/setup/platforms/staging/burp/
                       (keeps newest burpsuite*.jar; also clears download temps)
  --include-all        All of the above

Scope:
  --project NAME       Only clean under projects/NAME/ (still applies repo .venv /
                       staging if those flags are included)

Other:
  -y, --yes            Delete without prompting
  --ask-per-item       Prompt once per item
  --dry-run            Preview only
  -h, --help           This help

Examples:
  ./scripts/clean.sh --dry-run
  ./scripts/clean.sh --include-codebase --include-captures -y
  ./scripts/clean.sh --include-staging -y
  ./scripts/clean.sh --project mytarget --include-all --dry-run
EOF
}

AUTO_YES=0
ASK_PER_ITEM=0
DRY_RUN=0
PROJECT_FILTER=""

INCLUDE_VENV=0
INCLUDE_LOGS=0
INCLUDE_CAPTURES=0
INCLUDE_CODEBASE=0
INCLUDE_SESSIONS=0
INCLUDE_STAGING=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help|help) usage; exit 0 ;;
    -y|--yes) AUTO_YES=1 ;;
    --ask-per-item) ASK_PER_ITEM=1 ;;
    --dry-run) DRY_RUN=1 ;;
    --project)
      shift
      PROJECT_FILTER="${1:?--project requires a name}"
      ;;
    --include-venv) INCLUDE_VENV=1 ;;
    --include-logs) INCLUDE_LOGS=1 ;;
    --include-captures) INCLUDE_CAPTURES=1 ;;
    --include-codebase) INCLUDE_CODEBASE=1 ;;
    --include-sessions) INCLUDE_SESSIONS=1 ;;
    --include-staging) INCLUDE_STAGING=1 ;;
    --include-all)
      INCLUDE_VENV=1
      INCLUDE_LOGS=1
      INCLUDE_CAPTURES=1
      INCLUDE_CODEBASE=1
      INCLUDE_SESSIONS=1
      INCLUDE_STAGING=1
      ;;
    *)
      burp_err "Unknown option: $1"
      usage >&2
      exit 2
      ;;
  esac
  shift
done

if [[ -n "$PROJECT_FILTER" && ! -d "$ROOT/projects/$PROJECT_FILTER" ]]; then
  burp_err "Unknown project: $PROJECT_FILTER (expected under projects/)"
  exit 2
fi

projects_glob() {
  # Echo a glob root for find/globs — either one project or all
  if [[ -n "$PROJECT_FILTER" ]]; then
    printf '%s' "$ROOT/projects/$PROJECT_FILTER"
  else
    printf '%s' "$ROOT/projects"
  fi
}

PROJ_ROOT="$(projects_glob)"

declare -a ITEM_LABELS=()
declare -a ITEM_PATHS=()

add_item() {
  local label=$1 path=$2
  [[ -e "$path" || -L "$path" ]] || return 0
  ITEM_LABELS+=("$label")
  ITEM_PATHS+=("$path")
}

# Dedup by path
path_seen() {
  local needle=$1 p
  for p in "${ITEM_PATHS[@]+"${ITEM_PATHS[@]}"}"; do
    [[ "$p" == "$needle" ]] && return 0
  done
  return 1
}

add_item_unique() {
  local label=$1 path=$2
  path_seen "$path" && return 0
  add_item "$label" "$path"
}

rel_from_projects() {
  local path=$1
  path="${path#"$ROOT/projects/"}"
  printf '%s' "$path"
}

# --- default targets ---
if [[ -n "$PROJECT_FILTER" ]]; then
  while IFS= read -r -d '' p; do
    add_item_unique "__pycache__" "$p"
  done < <(find "$PROJ_ROOT" -type d -name '__pycache__' -print0 2>/dev/null)
else
  while IFS= read -r -d '' p; do
    add_item_unique "__pycache__" "$p"
  done < <(find "$ROOT" -path "$ROOT/.venv" -prune -o -type d -name '__pycache__' -print0 2>/dev/null)
fi

while IFS= read -r -d '' p; do
  add_item_unique "MCP audit ($(rel_from_projects "$(dirname "$p")"))" "$p"
done < <(find "$PROJ_ROOT" -type d -path '*/logs/burp-mcp' -print0 2>/dev/null)

while IFS= read -r -d '' p; do
  add_item_unique "logs/latest ($(rel_from_projects "$(dirname "$p")"))" "$p"
done < <(find "$PROJ_ROOT" -maxdepth 3 \( -type l -o -type f \) -path '*/logs/latest' -print0 2>/dev/null)

# maintainer/temp is repo-wide (skip when scoped to a single hunt)
if [[ -z "$PROJECT_FILTER" ]]; then
  shopt -s nullglob
  for p in "$ROOT/maintainer/temp/"*; do
    base="$(basename "$p")"
    [[ "$base" == "README.md" || "$base" == ".gitignore" ]] && continue
    add_item_unique "maintainer temp" "$p"
  done
  shopt -u nullglob
fi

# --- opt-in ---
if [[ "$INCLUDE_VENV" -eq 1 ]]; then
  add_item_unique "Python venv" "$ROOT/.venv"
fi

if [[ "$INCLUDE_LOGS" -eq 1 ]]; then
  # With --project, PROJ_ROOT is projects/<name> → RUN_IDs are depth 1 under logs/
  # Without, PROJ_ROOT is projects/ → RUN_IDs are projects/<name>/logs/<RUN_ID> (depth 3)
  while IFS= read -r -d '' p; do
    base="$(basename "$p")"
    [[ "$base" == "burp-mcp" || "$base" == "latest" || "$base" == "README.md" ]] && continue
    [[ "$base" =~ ^[0-9]{4}- ]] || continue
    add_item_unique "log run ($(rel_from_projects "$p"))" "$p"
  done < <(
    if [[ -n "$PROJECT_FILTER" ]]; then
      find "$PROJ_ROOT/logs" -mindepth 1 -maxdepth 1 -type d -print0 2>/dev/null
    else
      find "$PROJ_ROOT" -mindepth 3 -maxdepth 3 -type d -path '*/logs/*' -print0 2>/dev/null
    fi
  )
fi

if [[ "$INCLUDE_CAPTURES" -eq 1 ]]; then
  while IFS= read -r -d '' p; do
    add_item_unique "capture ($(rel_from_projects "$(dirname "$p")"))" "$p"
  done < <(
    if [[ -n "$PROJECT_FILTER" ]]; then
      find "$PROJ_ROOT/logs" -mindepth 2 -maxdepth 2 -type d -name capture -print0 2>/dev/null
    else
      find "$PROJ_ROOT" -type d -path '*/logs/*/capture' -print0 2>/dev/null
    fi
  )
fi

if [[ "$INCLUDE_CODEBASE" -eq 1 ]]; then
  if [[ -n "$PROJECT_FILTER" ]]; then
    add_item_unique "codebase ($PROJECT_FILTER)" "$PROJ_ROOT/codebase"
  else
    while IFS= read -r -d '' p; do
      add_item_unique "codebase ($(rel_from_projects "$(dirname "$p")"))" "$p"
    done < <(find "$PROJ_ROOT" -mindepth 2 -maxdepth 2 -type d -name codebase -print0 2>/dev/null)
  fi
fi

if [[ "$INCLUDE_SESSIONS" -eq 1 ]]; then
  if [[ -n "$PROJECT_FILTER" ]]; then
    add_item_unique "sessions ($PROJECT_FILTER)" "$PROJ_ROOT/sessions"
  else
    while IFS= read -r -d '' p; do
      add_item_unique "sessions ($(rel_from_projects "$(dirname "$p")"))" "$p"
    done < <(find "$PROJ_ROOT" -mindepth 2 -maxdepth 2 -type d -name sessions -print0 2>/dev/null)
  fi
fi

# Old staged Burp jars (keep newest by sort -V) + download temps — repo-wide
if [[ "$INCLUDE_STAGING" -eq 1 ]]; then
  STAGE_DIR="$ROOT/scripts/setup/platforms/staging/burp"
  if [[ -d "$STAGE_DIR" ]]; then
    shopt -s nullglob
    local_jars=("$STAGE_DIR"/burpsuite*.jar)
    shopt -u nullglob
    if [[ ${#local_jars[@]} -gt 1 ]]; then
      mapfile -t sorted_jars < <(printf '%s\n' "${local_jars[@]}" | sort -V)
      keep="${sorted_jars[-1]}"
      for ((i = 0; i < ${#sorted_jars[@]} - 1; i++)); do
        add_item_unique "old staged jar (keep $(basename "$keep"))" "${sorted_jars[$i]}"
      done
    fi
    shopt -s nullglob
    for p in "$STAGE_DIR"/.burp-jar.* "$STAGE_DIR"/.burp-jar-meta.*; do
      add_item_unique "staging download temp" "$p"
    done
    shopt -u nullglob
  fi
fi

if [[ ${#ITEM_PATHS[@]} -eq 0 ]]; then
  burp_ok "Nothing to clean"
  exit 0
fi

echo
burp_info "Cleanup preview (${#ITEM_PATHS[@]} item(s)):"
for i in "${!ITEM_LABELS[@]}"; do
  printf '  • [%s] %s\n' "${ITEM_LABELS[$i]}" "${ITEM_PATHS[$i]}"
done
echo

if [[ "$INCLUDE_SESSIONS" -eq 1 ]]; then
  burp_warn "--include-sessions removes auth tokens (re-login required)"
fi
if [[ "$INCLUDE_CODEBASE" -eq 1 ]]; then
  burp_warn "--include-codebase removes LFI/JS pulls (re-run project lfi/pull)"
fi
if [[ "$INCLUDE_STAGING" -eq 1 ]]; then
  burp_info "--include-staging keeps the newest scripts/setup/platforms/staging/burp/burpsuite*.jar"
fi

if [[ "$DRY_RUN" == "1" ]]; then
  burp_info "Dry run — no files removed"
  exit 0
fi

confirm_item() {
  local label=$1 path=$2
  if [[ "$AUTO_YES" == "1" ]]; then
    return 0
  fi
  if [[ "$ASK_PER_ITEM" == "1" && -t 0 ]]; then
    read -r -p "Delete ${label} (${path})? [y/N] " ans
    case "$ans" in y|Y|yes|Yes) return 0 ;; *) return 1 ;; esac
  fi
  return 0
}

if [[ "$AUTO_YES" != "1" && "$ASK_PER_ITEM" != "1" && -t 0 ]]; then
  if burp_confirm "Delete all items above"; then
    AUTO_YES=1
  else
    burp_info "Aborted"
    exit 0
  fi
elif [[ "$AUTO_YES" != "1" && "$ASK_PER_ITEM" != "1" && ! -t 0 ]]; then
  burp_err "No TTY — pass -y/--yes or --dry-run"
  exit 1
fi

deleted=0
for i in "${!ITEM_PATHS[@]}"; do
  path="${ITEM_PATHS[$i]}"
  label="${ITEM_LABELS[$i]}"
  if ! confirm_item "$label" "$path"; then
    burp_info "Skipped: $path"
    continue
  fi
  rm -rf "$path"
  burp_ok "Removed: $path"
  deleted=$((deleted + 1))
done

burp_ok "Clean complete ($deleted item(s) removed)"
