# Shipped: Burp MCP bridge

**Shipped:** 2026-07-15 (updated 2026-07-21)  
**System doc:** [../../systems/core/bridge.md](../../systems/core/bridge.md)

## What

`core/bridge.py` — Python MCP stdio server with persistent SSE session to Burp and **policy gate** on every `call_tool`.

## Why

- Single long-lived Burp connection for 27 MCP tools
- Enforce `projects/<target>/config/policy.yml` at the MCP boundary

## Components

| Path | Purpose |
|------|---------|
| `core/bridge.py` | MCP server → Burp SSE client |
| `core/lib/policy.py` | Policy loader + enforcement |
| `core/mcp.sh` | Resolves Python, execs bridge |

## Environment

`BURP_MCP_WINDOWS_HOST`, `BURP_MCP_PORT`, `BURP_MCP_HOST_HEADER`, `BURP_MCP_ORIGIN`, `BURP_ALLOW_DESTRUCTIVE`  
Optional: `BURP_POLICY_PATH` (otherwise policy from cwd under `projects/<target>/`).

Python: repo `.venv` (see `requirements.txt`) or `BURP_MCP_PYTHON` override.

## Verify

```bash
./scripts/policy_test.sh
./scripts/test.sh
```

Bridge stderr on start: `policy: <project> v1 (...)`

## Commits

- `2e3f33c` — feat: add Burp MCP stdio bridge for Cursor on WSL
- `02811a2` — feat(core): project policy enforcement, bridge gate
