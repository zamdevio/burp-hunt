#!/usr/bin/env bash
# Burp MCP stdio entrypoint for Cursor and other MCP hosts.
set -euo pipefail

CORE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BURP_REPO_ANCHOR="$CORE_DIR/mcp.sh"
# shellcheck source=/dev/null
source "$CORE_DIR/../scripts/lib/repo.sh"
ROOT="$(burp_export_repo_root)"

# shellcheck source=/dev/null
source "$ROOT/scripts/setup/lib.sh"

PYTHON="$(burp_resolve_python)" || {
  burp_err "No Python found. Run: ./scripts/setup/python.sh"
  exit 1
}

burp_export_mcp_connect_env || {
  burp_err "Cannot detect Burp MCP host — set BURP_MCP_WINDOWS_HOST or run ./scripts/setup/env.sh --write -y"
  exit 1
}

BRIDGE="$(burp_core_bridge_py)"
if [[ ! -f "$BRIDGE" ]]; then
  burp_err "Bridge not found: $BRIDGE"
  exit 1
fi

# Policy: bridge loads projects/<name>/config/policy.yml when cwd is under that project
# (or BURP_POLICY_PATH). No BURP_PROJECT pin — open the hunt folder in Cursor.

exec "$PYTHON" "$BRIDGE"
