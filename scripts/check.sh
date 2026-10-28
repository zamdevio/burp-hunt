#!/usr/bin/env bash

set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/repo.sh
source "$ROOT/scripts/lib/repo.sh"
export BURP_REPO_ROOT="$(burp_export_repo_root)"
# shellcheck source=lib/help.sh
source "$ROOT/scripts/lib/help.sh"
# shellcheck source=setup/lib.sh
source "$ROOT/scripts/setup/lib.sh"

if burp_wants_help "$@"; then
  burp_show_help "check.sh" "TCP + SSE connectivity smoke test to Burp MCP" \
"./scripts/check.sh

Environment: BURP_MCP_WINDOWS_HOST, BURP_MCP_PORT, BURP_MCP_HOST_HEADER"
  exit 0
fi

heading() {
    printf '\n\033[1;36m%s\033[0m\n' "$1"
}

success() {
    printf '\033[1;32m[PASS]\033[0m %s\n' "$1"
}

warning() {
    printf '\033[1;33m[WARN]\033[0m %s\n' "$1"
}

failure() {
    printf '\033[1;31m[FAIL]\033[0m %s\n' "$1"
}

burp_export_mcp_connect_env || {
  failure "Could not detect Burp MCP host — set BURP_MCP_WINDOWS_HOST or run ./scripts/setup/env.sh --write -y"
  exit 1
}

PORT="${BURP_MCP_PORT}"
TIMEOUT="${BURP_MCP_TIMEOUT:-5}"
HOST_HEADER="${BURP_MCP_HOST_HEADER}"
WINDOWS_HOST="${BURP_MCP_WINDOWS_HOST}"

MCP_URL="http://${WINDOWS_HOST}:${PORT}/"
RESPONSE_FILE="$(mktemp)"

cleanup() {
    rm -f "$RESPONSE_FILE"
}

trap cleanup EXIT

require_command() {
    if ! command -v "$1" >/dev/null 2>&1; then
        failure "Required command not found: $1"
        exit 1
    fi
}

require_command curl
require_command grep

# Dependency-free TCP probe: bash /dev/tcp under `timeout`; falls back to nc
# with platform-correct flags, then curl as last resort.
tcp_probe() {
    local host=$1 port=$2 timeout=$3
    if command -v timeout >/dev/null 2>&1 && [[ -n "$host" && "$port" =~ ^[0-9]+$ ]]; then
        timeout "$timeout" bash -c "exec 3<>/dev/tcp/'$host'/'$port'" 2>/dev/null
        return $?
    fi
    if command -v nc >/dev/null 2>&1; then
        case "$(uname -s)" in
            Darwin) nc -z -G "$timeout" "$host" "$port" 2>/dev/null ;;
            MINGW*|MSYS*|CYGWIN*) nc -z "$host" "$port" 2>/dev/null ;;
            *) nc -z -w "$timeout" "$host" "$port" 2>/dev/null ;;
        esac
        return $?
    fi
    curl --silent --output /dev/null --connect-timeout "$timeout" --max-time "$timeout" \
        "http://${host}:${port}/" >/dev/null 2>&1
    return $?
}

heading "Burp Suite MCP diagnostic"

burp_kv "platform" "$(burp_host_platform)"
burp_kv "MCP host" "${WINDOWS_HOST:-not detected}"
burp_kv "MCP port" "$PORT"
burp_kv "Network URL" "$MCP_URL"
burp_kv "HTTP Host header" "$HOST_HEADER"
if burp_is_wsl; then
  burp_kv "WSL mode" "$(burp_wsl_networking_mode 2>/dev/null || echo unknown)"
  burp_kv "WSL gateway" "$(burp_detect_gateway_ip 2>/dev/null || echo "(none)")"
  burp_kv "WSL subnet" "$(burp_detect_wsl_subnet 2>/dev/null || echo "(none)")"
fi

heading "1. TCP connectivity"

if tcp_probe "$WINDOWS_HOST" "$PORT" "$TIMEOUT"; then
    success "Host can reach ${WINDOWS_HOST}:${PORT}."
else
    failure "Host cannot reach ${WINDOWS_HOST}:${PORT}."
    if burp_is_wsl; then
        # Read-only Windows diagnosis (no firewall mutation).
        burp_diagnose_mcp_tcp_failure || true
        diag="${BURP_MCP_DIAG_CLASS:-}"
        # Healthy Windows config during TCP failure → escalate to investigate.
        [[ "$diag" == "ok" ]] && diag="ok_investigate"
        BURP_MCP_DIAG_CLASS="$diag"
        case "$diag" in
            firewall_missing|firewall_stale|firewall_disabled)
                printf '\nRepair (explicit; may prompt UAC):\n'
                printf '  ./scripts/setup/wsl/mcp-firewall.sh --apply --elevate\n'
                printf '  # or: ./scripts/setup/env.sh --fix-firewall\n'
                ;;
            loopback_only|no_listener)
                printf '\nBurp MCP on Windows must be enabled and listening on 0.0.0.0:%s\n' "$PORT"
                printf '  Disable the MCP extension before editing Advanced → Server, then re-enable.\n'
                ;;
            ok_investigate)
                printf '\nWindows side looks configured; check Burp host 0.0.0.0 and WSL/HNS state.\n'
                ;;
        esac
    fi
    exit 2
fi

heading "2. Direct HTTP request"

DIRECT_STATUS="$(
    curl \
        --silent \
        --output /dev/null \
        --write-out '%{http_code}' \
        --max-time "$TIMEOUT" \
        "$MCP_URL" 2>/dev/null || true
)"

case "$DIRECT_STATUS" in
    200)
        success "The MCP endpoint accepts the gateway IP as its Host header."
        ;;
    403)
        warning "The server is reachable but rejects Host: ${WINDOWS_HOST}:${PORT}."
        ;;
    000)
        warning "No complete HTTP status was received from the direct request."
        ;;
    *)
        warning "Direct request returned HTTP ${DIRECT_STATUS}."
        ;;
esac

heading "3. MCP SSE request with approved Host header"

CURL_EXIT=0

curl \
    --silent \
    --show-error \
    --include \
    --no-buffer \
    --max-time "$TIMEOUT" \
    --header "Host: ${HOST_HEADER}" \
    "$MCP_URL" >"$RESPONSE_FILE" 2>&1 || CURL_EXIT=$?

cat "$RESPONSE_FILE"

echo

if grep -qE '^HTTP/[0-9.]+ 200' "$RESPONSE_FILE"; then
    success "The MCP server returned HTTP 200."
else
    failure "The MCP server did not return HTTP 200 with the overridden Host header."
    exit 3
fi

if grep -qi '^Content-Type: text/event-stream' "$RESPONSE_FILE"; then
    success "The endpoint is serving an SSE stream."
else
    failure "The response is not an MCP SSE stream."
    exit 4
fi

if grep -q '^event: endpoint' "$RESPONSE_FILE" &&
   grep -qE '^data: .*[?&]?sessionId=' "$RESPONSE_FILE"; then
    success "Burp created an MCP session endpoint."
else
    failure "No MCP session endpoint was found in the response."
    exit 5
fi

if [[ "$CURL_EXIT" -eq 28 ]]; then
    success "The curl timeout was expected because the SSE connection stays open."
elif [[ "$CURL_EXIT" -ne 0 ]]; then
    warning "curl exited with code ${CURL_EXIT} after receiving the response."
fi

heading "Result"

success "Burp Suite MCP is reachable."
printf 'Upstream address: %s\n' "$MCP_URL"
printf 'Required Host:    %s\n' "$HOST_HEADER"
printf '\nUse core/mcp.sh via Cursor, or ./scripts/test.sh for a full MCP handshake.\n'

