#!/usr/bin/env bash

set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/help.sh
source "$ROOT/scripts/lib/help.sh"
# shellcheck source=lib/repo.sh
source "$ROOT/scripts/lib/repo.sh"
export BURP_REPO_ROOT="$(burp_export_repo_root)"
# shellcheck source=setup/lib.sh
source "$ROOT/scripts/setup/lib.sh"

if burp_wants_help "$@"; then
  burp_show_help "test.sh" "full Burp MCP end-to-end diagnostic" \
"./scripts/test.sh

Tests: SSE session, MCP initialize, tools/list, url_encode tool call.

Environment: BURP_MCP_WINDOWS_HOST, BURP_MCP_PORT, BURP_MCP_HOST_HEADER,
             BURP_MCP_ORIGIN, BURP_MCP_TIMEOUT"
  exit 0
fi

burp_export_mcp_connect_env || {
  printf '\033[1;31m[FAIL]\033[0m %s\n' \
    "Could not detect Burp MCP host — set BURP_MCP_WINDOWS_HOST or run ./scripts/setup/env.sh --write -y" >&2
  exit 1
}

PORT="${BURP_MCP_PORT}"
TIMEOUT="${BURP_MCP_TIMEOUT:-10}"
HOST_HEADER="${BURP_MCP_HOST_HEADER}"
ORIGIN="${BURP_MCP_ORIGIN}"
WINDOWS_HOST="${BURP_MCP_WINDOWS_HOST}"

BASE_URL="http://${WINDOWS_HOST}:${PORT}/"

WORK_DIR="$(mktemp -d)"
SSE_FILE="${WORK_DIR}/sse.log"
POST_BODY_FILE="${WORK_DIR}/post-body.log"

SSE_PID=""
SESSION_ID=""
POST_URL=""

cleanup() {
    local exit_code=$?

    if [[ -n "$SSE_PID" ]] && kill -0 "$SSE_PID" 2>/dev/null; then
        kill "$SSE_PID" 2>/dev/null || true
        wait "$SSE_PID" 2>/dev/null || true
    fi

    rm -rf "$WORK_DIR"
    exit "$exit_code"
}

trap cleanup EXIT INT TERM

heading() {
    printf '\n\033[1;36m%s\033[0m\n' "$1"
}

info() {
    printf '\033[1;34m[INFO]\033[0m %s\n' "$1"
}

success() {
    printf '\033[1;32m[PASS]\033[0m %s\n' "$1"
}

warning() {
    printf '\033[1;33m[WARN]\033[0m %s\n' "$1"
}

failure() {
    printf '\033[1;31m[FAIL]\033[0m %s\n' "$1" >&2
}

require_command() {
    if ! command -v "$1" >/dev/null 2>&1; then
        failure "Required command not found: $1"
        exit 1
    fi
}

show_sse_log() {
    heading "SSE log"

    if [[ -s "$SSE_FILE" ]]; then
        cat "$SSE_FILE"
    else
        warning "No SSE data was received."
    fi
}

wait_for_pattern() {
    local pattern="$1"
    local description="$2"
    local attempts=$((TIMEOUT * 10))

    for ((i = 1; i <= attempts; i++)); do
        if grep -qE "$pattern" "$SSE_FILE" 2>/dev/null; then
            return 0
        fi

        if [[ -n "$SSE_PID" ]] && ! kill -0 "$SSE_PID" 2>/dev/null; then
            failure "The SSE connection terminated while waiting for ${description}."
            show_sse_log
            return 1
        fi

        sleep 0.1
    done

    failure "Timed out after ${TIMEOUT}s waiting for ${description}."
    show_sse_log
    return 1
}

post_json() {
    local label="$1"
    local json_payload="$2"
    local status

    : >"$POST_BODY_FILE"

    status="$(
        curl \
            --silent \
            --show-error \
            --output "$POST_BODY_FILE" \
            --write-out '%{http_code}' \
            --max-time "$TIMEOUT" \
            --header "Host: ${HOST_HEADER}" \
            --header "Origin: ${ORIGIN}" \
            --header 'Content-Type: application/json' \
            --header 'Accept: application/json, text/event-stream' \
            --data "$json_payload" \
            "$POST_URL"
    )"

    if [[ "$status" != "202" && "$status" != "200" ]]; then
        failure "${label} returned HTTP ${status}."

        if [[ -s "$POST_BODY_FILE" ]]; then
            printf '\nResponse body:\n'
            cat "$POST_BODY_FILE"
            printf '\n'
        fi

        return 1
    fi

    success "${label} accepted with HTTP ${status}."
}

require_command curl
require_command grep
require_command sed
require_command awk

heading "Burp Suite MCP end-to-end test"

printf 'Windows host:     %s\n' "${WINDOWS_HOST:-not detected}"
printf 'MCP port:         %s\n' "$PORT"
printf 'Base URL:         %s\n' "$BASE_URL"
printf 'HTTP Host header: %s\n' "$HOST_HEADER"
printf 'Origin:           %s\n' "$ORIGIN"
printf 'Timeout:          %ss\n' "$TIMEOUT"

heading "1. Open SSE connection"

curl \
    --silent \
    --show-error \
    --no-buffer \
    --header "Host: ${HOST_HEADER}" \
    --header "Origin: ${ORIGIN}" \
    --header 'Accept: text/event-stream' \
    "$BASE_URL" >"$SSE_FILE" 2>&1 &

SSE_PID=$!

info "SSE process started with PID ${SSE_PID}."

wait_for_pattern \
    '^data: .*[?&]sessionId=[^[:space:]]+' \
    'the MCP session endpoint'

SESSION_ID="$(
    sed -nE \
        's/^data: .*[?&]sessionId=([^[:space:]&]+).*$/\1/p' \
        "$SSE_FILE" |
    head -n 1
)"

if [[ -z "$SESSION_ID" ]]; then
    failure "The SSE endpoint responded, but no session ID could be extracted."
    show_sse_log
    exit 1
fi

POST_URL="${BASE_URL}?sessionId=${SESSION_ID}"

success "MCP SSE session created."
printf 'Session ID: %s\n' "$SESSION_ID"
printf 'POST URL:   %s\n' "$POST_URL"

heading "2. Initialize MCP session"

post_json \
    'initialize' \
    '{
        "jsonrpc": "2.0",
        "id": 1,
        "method": "initialize",
        "params": {
            "protocolVersion": "2024-11-05",
            "capabilities": {},
            "clientInfo": {
                "name": "burp-mcp-diagnostic",
                "version": "1.0.0"
            }
        }
    }'

wait_for_pattern \
    '"id"[[:space:]]*:[[:space:]]*1.*"result"' \
    'the initialize response'

if grep -q '"name"[[:space:]]*:[[:space:]]*"burp-suite"' "$SSE_FILE"; then
    success "Burp Suite identified itself as the MCP server."
else
    warning "Initialize succeeded, but the expected server name was not found."
fi

heading "3. Send initialized notification"

post_json \
    'notifications/initialized' \
    '{
        "jsonrpc": "2.0",
        "method": "notifications/initialized"
    }'

heading "4. Request MCP tool list"

post_json \
    'tools/list' \
    '{
        "jsonrpc": "2.0",
        "id": 2,
        "method": "tools/list",
        "params": {}
    }'

wait_for_pattern \
    '"id"[[:space:]]*:[[:space:]]*2.*"tools"' \
    'the MCP tool list'

TOOL_COUNT="$(
    grep '"id"[[:space:]]*:[[:space:]]*2' "$SSE_FILE" |
    grep -o '"name"[[:space:]]*:[[:space:]]*"[^"]*"' |
    wc -l |
    tr -d ' '
)"

success "Burp MCP returned its tool list."
printf 'Detected tools: %s\n' "$TOOL_COUNT"

heading "5. Execute harmless MCP tool"

post_json \
    'tools/call: url_encode' \
    '{
        "jsonrpc": "2.0",
        "id": 3,
        "method": "tools/call",
        "params": {
            "name": "url_encode",
            "arguments": {
                "content": "hello world"
            }
        }
    }'

wait_for_pattern \
    '"id"[[:space:]]*:[[:space:]]*3.*("result"|"error")' \
    'the url_encode tool response'

TOOL_RESPONSE="$(
    grep '"id"[[:space:]]*:[[:space:]]*3' "$SSE_FILE" |
    tail -n 1
)"

if printf '%s' "$TOOL_RESPONSE" |
    grep -q '"error"[[:space:]]*:'; then
    failure "Burp returned an error when executing url_encode."
    printf '%s\n' "$TOOL_RESPONSE"
    exit 1
fi

if printf '%s' "$TOOL_RESPONSE" | grep -q 'hello%20world'; then
    success "The url_encode tool executed correctly: hello%20world"
else
    success "The url_encode tool returned a successful MCP result."
    printf 'Response: %s\n' "$TOOL_RESPONSE"
fi

heading "Result"

success "Burp Suite MCP is fully usable from WSL."
printf '\n'
printf 'Verified:\n'
printf '  - SSE transport connection\n'
printf '  - Session creation\n'
printf '  - MCP initialization\n'
printf '  - Tool discovery\n'
printf '  - Tool execution\n'
printf '\n'
printf 'Server: burp-suite\n'
printf 'URL:    %s\n' "$BASE_URL"
printf 'Tools:  %s\n' "$TOOL_COUNT"
