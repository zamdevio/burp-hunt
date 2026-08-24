#!/usr/bin/env python3
"""Merge or create MCP server entries in JSON config files."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Any


def merge_mcp(path: Path, name: str, command: str, args: list[str] | None = None) -> None:
    args = args or []
    if path.is_file():
        try:
            raw = path.read_text(encoding="utf-8")
            data = json.loads(raw) if raw.strip() else {}
        except json.JSONDecodeError as exc:
            raise SystemExit(f"Invalid JSON in {path}: {exc}") from exc
        if not isinstance(data, dict):
            raise SystemExit(f"Expected JSON object at top level in {path}")
    else:
        data = {}

    # Continue.dev uses a different shape sometimes — still set mcpServers if present or create it
    servers: dict[str, Any]
    if "mcpServers" in data and isinstance(data["mcpServers"], dict):
        servers = data["mcpServers"]
    else:
        servers = data.setdefault("mcpServers", {})
        if not isinstance(servers, dict):
            raise SystemExit(f"mcpServers is not an object in {path}")

    servers[name] = {"command": command, "args": args}
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")


def main() -> int:
    ap = argparse.ArgumentParser(description="Merge MCP server into a JSON config file")
    ap.add_argument("path", type=Path)
    ap.add_argument("--name", default="burp")
    ap.add_argument("--command", required=True)
    ap.add_argument("--arg", action="append", default=[], dest="args")
    args = ap.parse_args()
    merge_mcp(args.path, args.name, args.command, args.args)
    print(args.path)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
