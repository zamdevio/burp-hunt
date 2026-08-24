#!/usr/bin/env bash
# Register Burp MCP in IDE/CLI configs (Cursor, Codex, Claude, …).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
source "$SCRIPT_DIR/lib.sh"
# shellcheck source=../lib/help.sh
source "$SCRIPT_DIR/../lib/help.sh"

ROOT="$(burp_repo_root)"
MCP_SH="$(burp_core_mcp_sh)"
MERGE_PY="$SCRIPT_DIR/merge_mcp.py"
CURSOR_CMD='${workspaceFolder}/core/mcp.sh'

# Literal placeholder for display (not bash expansion — set -u safe).
MCP_CURSOR_DISPLAY='${workspaceFolder}/core/mcp.sh'

declare -a BACKEND_IDS=()
declare -a BACKEND_LABELS=()
declare -a BACKEND_TYPES=()
declare -a BACKEND_TARGETS=()

usage() {
  cat <<'EOF'
mcp.sh — register Burp MCP in IDE/CLI configs

Usage:
  ./scripts/setup/mcp.sh [options]

Options:
  --list              List detected MCP targets and exit
  --dry-run           Show actions without writing
  --all               Select all targets (non-interactive with -y)
  -y, --yes           Skip confirmation prompts
  -h, --help          This help

Interactive flow:
  1. Enter target numbers (e.g. 1 3) or 'all' — not y/n
  2. Confirm with y/N

Backends:
  cursor_json     Cursor / VS Code style mcp.json
  codex_cli       OpenAI Codex (codex mcp add/remove)
  json_merge      Claude Code, Claude Desktop, Windsurf, Continue, …

Policy: loaded from projects/<target>/config/policy.yml when the IDE cwd
is under that project (or scripts pass --project-root / BURP_POLICY_PATH).
EOF
}

register_backend() {
  local id=$1 label=$2 type=$3 target=${4:-}
  BACKEND_IDS+=("$id")
  BACKEND_LABELS+=("$label")
  BACKEND_TYPES+=("$type")
  BACKEND_TARGETS+=("$target")
}

discover_backends() {
  BACKEND_IDS=() BACKEND_LABELS=() BACKEND_TYPES=() BACKEND_TARGETS=()

  register_backend "cursor-repo" "Cursor — repo .cursor/mcp.json" "cursor_json" "$ROOT/.cursor/mcp.json"
  register_backend "cursor-user" "Cursor — user ~/.cursor/mcp.json" "cursor_json" "$HOME/.cursor/mcp.json"

  if command -v codex >/dev/null 2>&1; then
    register_backend "codex" "OpenAI Codex — codex mcp" "codex_cli" ""
  fi

  register_backend "claude-code" "Claude Code — ~/.claude/mcp.json" "json_merge" "$HOME/.claude/mcp.json"
  register_backend "claude-config" "Claude — ~/.config/claude/mcp.json" "json_merge" "$HOME/.config/claude/mcp.json"

  if [[ -d "$HOME/.config/Claude" || -f "$HOME/.config/Claude/claude_desktop_config.json" ]]; then
    register_backend "claude-desktop" "Claude Desktop — claude_desktop_config.json" "json_merge" \
      "$HOME/.config/Claude/claude_desktop_config.json"
  fi

  # Windsurf (Cursor fork) — same mcp.json shape
  if [[ -d "$HOME/.codeium/windsurf" || -f "$HOME/.codeium/windsurf/mcp_config.json" ]]; then
    register_backend "windsurf" "Windsurf — mcp_config.json" "json_merge" \
      "$HOME/.codeium/windsurf/mcp_config.json"
  fi

  # Continue.dev
  if [[ -d "$HOME/.continue" || -f "$HOME/.continue/config.json" ]]; then
    register_backend "continue" "Continue — ~/.continue/config.json (manual verify)" "json_merge" \
      "$HOME/.continue/config.json"
  fi
}

list_backends() {
  discover_backends
  burp_info "Burp MCP entrypoint: $MCP_SH"
  burp_info "Cursor placeholder: $MCP_CURSOR_DISPLAY"
  echo
  for i in "${!BACKEND_LABELS[@]}"; do
    printf '  [%s] %s\n' "$((i + 1))" "${BACKEND_LABELS[$i]}"
    printf '       type=%s  target=%s\n' "${BACKEND_TYPES[$i]}" "${BACKEND_TARGETS[$i]:-(cli)}"
  done
}

merge_json() {
  local target=$1 command=$2
  local py
  py="$(burp_resolve_python 2>/dev/null || command -v python3)"
  "$py" "$MERGE_PY" "$target" --command "$command"
}

apply_cursor_json() {
  local target=$1
  local cmd=$2
  if [[ "$DRY_RUN" == "1" ]]; then
    burp_info "[dry-run] write $target command=$cmd"
    return
  fi
  mkdir -p "$(dirname "$target")"
  if [[ "$target" == "$ROOT/.cursor/mcp.json" ]]; then
    cat > "$target" <<EOF
{
  "mcpServers": {
    "burp": {
      "command": "${cmd}",
      "args": []
    }
  }
}
EOF
  else
    merge_json "$target" "$cmd"
  fi
  burp_ok "Updated $target"
}

apply_codex() {
  if [[ "$DRY_RUN" == "1" ]]; then
    burp_info "[dry-run] codex mcp remove burp; codex mcp add burp -- $MCP_SH"
    return
  fi
  codex mcp remove burp 2>/dev/null || true
  codex mcp add burp -- "$MCP_SH"
  burp_ok "Registered via codex mcp (absolute path: $MCP_SH)"
}

apply_backend() {
  local idx=$1
  local type="${BACKEND_TYPES[$idx]}"
  local target="${BACKEND_TARGETS[$idx]}"
  local label="${BACKEND_LABELS[$idx]}"

  burp_info "Applying: $label"
  case "$type" in
    cursor_json)
      if [[ "$target" == "$ROOT/.cursor/mcp.json" ]]; then
        apply_cursor_json "$target" "$CURSOR_CMD"
      else
        apply_cursor_json "$target" "$MCP_SH"
      fi
      ;;
    codex_cli)
      apply_codex
      ;;
    json_merge)
      if [[ "$DRY_RUN" == "1" ]]; then
        burp_info "[dry-run] merge burp -> $target command=$MCP_SH"
      else
        merge_json "$target" "$MCP_SH"
        burp_ok "Updated $target"
      fi
      ;;
    *)
      burp_warn "Unknown backend type: $type"
      ;;
  esac
}

DRY_RUN=0
YES=0
SELECT_ALL=0
declare -a SELECTED_INDICES=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help|help) usage; exit 0 ;;
    --list) list_backends; exit 0 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --all) SELECT_ALL=1; shift ;;
    -y|--yes) YES=1; shift ;;
    *) burp_err "Unknown option: $1"; usage >&2; exit 2 ;;
  esac
done

# Preflight: interpreter the bridge will use
burp_info "Repo: $ROOT"
if PY="$(burp_resolve_python 2>/dev/null)"; then
  burp_info "Python: $PY"
  if ! "$PY" -c "import mcp, yaml, httpx" 2>/dev/null; then
    burp_warn "MCP deps missing in that Python (need mcp, pyyaml, httpx)"
    burp_warn "Fix: ./scripts/setup/python.sh"
  fi
else
  burp_err "No Python found — run ./scripts/setup/python.sh first"
  exit 1
fi

if [[ ! -x "$MCP_SH" && -f "$MCP_SH" ]]; then
  chmod +x "$MCP_SH" 2>/dev/null || true
fi
if [[ ! -f "$MCP_SH" ]]; then
  burp_err "Missing entrypoint: $MCP_SH"
  exit 1
fi

discover_backends

if [[ ${#BACKEND_IDS[@]} -eq 0 ]]; then
  burp_err "No MCP targets discovered"
  exit 1
fi

if [[ "$SELECT_ALL" == "1" ]]; then
  if ! burp_pick_indices "all" "${#BACKEND_IDS[@]}"; then
    burp_err "Internal error: failed to select all targets"
    exit 1
  fi
  SELECTED_INDICES=("${BURP_PICKED_INDICES[@]}")
else
  burp_info "Burp MCP command (Cursor): $MCP_CURSOR_DISPLAY"
  burp_info "Absolute path (Codex/Claude): $MCP_SH"
  echo
  burp_info "Select targets — enter numbers (e.g. 1 3) or 'all', not y/n:"
  for i in "${!BACKEND_LABELS[@]}"; do
    printf '  [%s] %s\n' "$((i + 1))" "${BACKEND_LABELS[$i]}"
  done
  echo
  if [[ ! -t 0 ]]; then
    burp_err "No TTY — use: ./scripts/setup/mcp.sh --all -y"
    exit 1
  fi
  if ! burp_prompt_pick "${#BACKEND_IDS[@]}" "Choice:"; then
    exit 1
  fi
  SELECTED_INDICES=("${BURP_PICKED_INDICES[@]}")
fi

echo
burp_info "Will configure:"
for idx in "${SELECTED_INDICES[@]}"; do
  printf '  • %s\n' "${BACKEND_LABELS[$idx]}"
done

if [[ "$YES" != "1" && "$DRY_RUN" != "1" && -t 0 ]]; then
  echo
  if ! burp_confirm "Continue"; then
    burp_info "Aborted"
    exit 0
  fi
fi

chmod +x "$MCP_SH" 2>/dev/null || true

APPLIED=0
for idx in "${SELECTED_INDICES[@]}"; do
  [[ "$idx" -ge 0 && "$idx" -lt ${#BACKEND_IDS[@]} ]] || continue
  apply_backend "$idx"
  APPLIED=$((APPLIED + 1))
done

if [[ "$APPLIED" -eq 0 ]]; then
  burp_err "Nothing was configured — no valid targets applied"
  exit 1
fi

burp_ok "Configured $APPLIED target(s). Reload MCP in your IDE/CLI (Cursor: Settings → Tools & MCP)"
