#!/usr/bin/env python3
"""Expose Burp Suite MCP over stdio for Cursor (SSE-only upstream)."""

from __future__ import annotations

import asyncio
import os
import sys
import time
from pathlib import Path

from mcp.client.session import ClientSession
from mcp.client.sse import sse_client
from mcp.server import NotificationOptions, Server
from mcp.server.models import InitializationOptions
from mcp.server.stdio import stdio_server
from mcp.types import (
    CallToolResult,
    GetPromptResult,
    ListPromptsResult,
    ListResourcesResult,
    ListToolsResult,
    ReadResourceResult,
    TextContent,
    Tool,
)

CORE_ROOT = Path(__file__).resolve().parent
REPO_ROOT = CORE_ROOT.parent
sys.path.insert(0, str(CORE_ROOT))

from lib.policy import PolicyEngine, PolicyViolation  # noqa: E402

PORT = os.environ.get("BURP_MCP_PORT", "9876")
# mcp.sh exports the probed host via burp_export_mcp_connect_env (mirrored → 127.0.0.1).
WINDOWS_HOST = os.environ.get("BURP_MCP_WINDOWS_HOST", "127.0.0.1")
HOST_HEADER = os.environ.get("BURP_MCP_HOST_HEADER", f"127.0.0.1:{PORT}")
ORIGIN = os.environ.get("BURP_MCP_ORIGIN", f"http://{HOST_HEADER}")
BURP_URL = os.environ.get("BURP_MCP_URL", f"http://{WINDOWS_HOST}:{PORT}")

HEADERS = {
    "Host": HOST_HEADER,
    "Origin": ORIGIN,
    "Accept": "text/event-stream",
}

server = Server("burp-suite-bridge")
burp: ClientSession | None = None
policy_engine = PolicyEngine.load()


def _require_burp() -> ClientSession:
    if burp is None:
        raise RuntimeError("Burp MCP client session is not connected")
    return burp


def _policy_status_line() -> str:
    if policy_engine.policy is None:
        return "policy: none (open a projects/<target>/ folder or pass --project-root)"
    p = policy_engine.policy
    return f"policy: {p.project} v{p.version} ({p.path})"


@server.list_tools()
async def list_tools() -> list[Tool]:
    result: ListToolsResult = await _require_burp().list_tools()
    return result.tools


@server.call_tool()
async def call_tool(name: str, arguments: dict | None) -> list[TextContent]:
    args = arguments or {}
    started = time.monotonic()
    decision = policy_engine.evaluate_tool(name, args)

    try:
        policy_engine.audit(name, args, decision, (time.monotonic() - started) * 1000)
    except OSError:
        pass

    if not decision.allowed:
        raise PolicyViolation(decision.reason)

    result: CallToolResult = await _require_burp().call_tool(name, args)
    content = list(result.content)
    if policy_engine.policy and content:
        updated: list[TextContent] = []
        for item in content:
            if isinstance(item, TextContent) and item.type == "text" and item.text:
                updated.append(
                    TextContent(
                        type="text",
                        text=policy_engine.truncate_response(item.text),
                    )
                )
            else:
                updated.append(item)
        return updated
    return content


@server.list_resources()
async def list_resources() -> ListResourcesResult:
    return await _require_burp().list_resources()


@server.read_resource()
async def read_resource(uri: str) -> ReadResourceResult:
    return await _require_burp().read_resource(uri)


@server.list_prompts()
async def list_prompts() -> ListPromptsResult:
    return await _require_burp().list_prompts()


@server.get_prompt()
async def get_prompt(name: str, arguments: dict[str, str] | None) -> GetPromptResult:
    return await _require_burp().get_prompt(name, arguments)


async def run() -> None:
    global burp

    print(_policy_status_line(), file=sys.stderr)

    async with sse_client(BURP_URL, headers=HEADERS, timeout=30, sse_read_timeout=300) as (
        read_stream,
        write_stream,
    ):
        async with ClientSession(read_stream, write_stream) as session:
            init = await session.initialize()
            burp = session

            async with stdio_server() as (stdio_read, stdio_write):
                await server.run(
                    stdio_read,
                    stdio_write,
                    InitializationOptions(
                        server_name=init.serverInfo.name,
                        server_version=init.serverInfo.version or "1.0.0",
                        capabilities=server.get_capabilities(
                            notification_options=NotificationOptions(),
                            experimental_capabilities={},
                        ),
                    ),
                )


def main() -> int:
    try:
        asyncio.run(run())
    except KeyboardInterrupt:
        return 0
    except Exception as exc:
        print(f"Burp MCP bridge failed: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
