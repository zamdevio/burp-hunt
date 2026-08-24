#!/usr/bin/env bash
# Back-compat shim → scripts/setup/wsl/mcp-firewall.sh
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
exec "$ROOT/scripts/setup/wsl/mcp-firewall.sh" "$@"
