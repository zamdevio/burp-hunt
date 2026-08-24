# Shipped: MCP integration

**Shipped:** 2026-07-15 (updated 2026-08-11)  
**System doc:** [../../systems/core/bridge.md](../../systems/core/bridge.md)

## What

Project-local **Burp MCP** for Cursor and compatible IDEs — stdio bridge to Burp Suite on Windows from WSL, with workspace-relative config.

## Why

- Burp MCP uses legacy SSE; Cursor `url` mode fails
- WSL mirrored vs NAT: probe `127.0.0.1` then gateway; native hosts use localhost
- Always rewrite Host/Origin to `127.0.0.1`
- NAT may need owned Windows Firewall rule (`BurpSuite-MCP-WSL`, LocalAddress=Any); diagnose/repair is WSL-only under `scripts/setup/wsl/`
- Burp MCP host must be set to `0.0.0.0` by the user (disable extension before editing Advanced → Server)
- Portable setup: `./scripts/setup/setup.sh` + `${workspaceFolder}/core/mcp.sh`
- Burp packs: `scripts/setup/platforms/{windows,unix,staging}`

## Components

| Path | Purpose |
|------|---------|
| `.cursor/mcp.json` | `{ "command": "${workspaceFolder}/core/mcp.sh" }` |
| `core/mcp.sh` | MCP entrypoint (`burp_export_mcp_connect_env`) |
| `scripts/setup/lib.sh` | Shared core helpers (logging, platform, MCP connect) |
| `scripts/setup/wsl/net.sh` | WSL gateway / subnet / `.wslconfig` mode (sourced) |
| `scripts/setup/wsl/firewall.sh` | WSL→Windows firewall diagnose helpers (sourced) |
| `scripts/setup/mcp.sh` | Interactive IDE config installer |
| `scripts/setup/python.sh` | Repo `.venv` + pip deps (`mcp>=1.0,<2`) |
| `scripts/setup/wsl/mcp-firewall.sh` | WSL-only CLI for diagnose / apply |
| `scripts/setup/wsl/mcp-firewall.ps1` | Owned rule BurpSuite-MCP-WSL |
| `scripts/setup/test_network.sh` | Unit tests for WSL net/firewall helpers |
| `scripts/check.sh` / `scripts/test.sh` | Connectivity verify (check is read-only; diagnoses on TCP fail) |

## Verify

```bash
./scripts/setup/python.sh
./scripts/setup/mcp.sh          # optional IDE registration
./scripts/setup/env.sh --check
./scripts/setup/test_network.sh
./scripts/check.sh && ./scripts/test.sh
# Cursor: Settings → Tools & MCP → burp
```

## Commits

- `2e3f33c` — feat: add Burp MCP stdio bridge for Cursor on WSL
