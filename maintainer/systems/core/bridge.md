# Burp MCP stdio bridge

**Status:** Shipped — [../shipped/core/bridge.md](../shipped/core/bridge.md)

## Problem

Burp Suite's MCP extension speaks **legacy SSE**, not Streamable HTTP. Cursor's default `url` MCP mode fails from WSL.

Burp validates `Host` / `Origin` as `127.0.0.1:9876`. The **TCP connect host** depends on where Burp runs and WSL networking:

| Host | TCP connect host | HTTP Host / Origin |
|------|------------------|--------------------|
| WSL → Windows Burp (mirrored) | `127.0.0.1` when reachable | `127.0.0.1:port` |
| WSL → Windows Burp (NAT) | WSL default-gateway IP when localhost unreachable | `127.0.0.1:port` |
| macOS / Linux / Windows (Burp local) | `127.0.0.1` | `127.0.0.1:port` |

`scripts/setup/lib.sh` **probes** live TCP first (authoritative), then falls back using `.wslconfig` mode from the **active Windows user** only (`scripts/setup/wsl/net.sh`). `core/mcp.sh` exports the winner before starting the bridge.

### NAT + Windows Firewall

Under classic WSL NAT, Windows may listen while still blocking WSL clients inbound. The repo owns **one** scoped host rule `BurpSuite-MCP-WSL` (`LocalAddress=Any`, WSL subnet, MCP port). Helpers live in `scripts/setup/wsl/` (WSL only — other platforms skip cleanly). It does **not** disable the firewall or broaden Hyper-V defaults.

**Manual Burp steps (scripts cannot set these):** enable the MCP extension; set server host to `0.0.0.0`. To edit Advanced → Server, disable the extension first, then re-enable.

```bash
./scripts/setup/wsl/mcp-firewall.sh --diagnose   # read-only
./scripts/setup/env.sh --fix-firewall            # confirm + UAC apply (+ legacy cleanup)
./scripts/check.sh                               # TCP fail → read-only classify
```

Mirrored mode does not require this rule; switching to mirrored is an optional alternative, not the default fix.

Platform packs for Burp install: `scripts/setup/platforms/{windows,unix,staging}`.

## Solution

```
Cursor  ──stdio──►  core/mcp.sh  ──►  core/bridge.py  ──SSE──►  Burp (Windows)
```

## Components

| File | Role |
|------|------|
| `.cursor/mcp.json` | `"command": "${workspaceFolder}/core/mcp.sh"` |
| `core/mcp.sh` | Entrypoint; resolves Python + `burp_export_mcp_connect_env` |
| `core/bridge.py` | MCP stdio server; policy gate on `call_tool` |
| `core/lib/policy.py` | Policy loader — [policy.md](./policy.md) |
| `scripts/setup/lib.sh` | Core setup helpers (logging, platform, MCP connect) |
| `scripts/setup/wsl/net.sh` | WSL gateway / subnet / networking mode (sourced) |
| `scripts/setup/wsl/firewall.sh` | NAT firewall diagnose helpers (sourced) |
| `scripts/setup/wsl/mcp-firewall.sh` | WSL-only firewall diagnose/apply CLI |
| `scripts/setup/python.sh` | Create `.venv`, install `requirements.txt` |
| `scripts/check.sh` / `scripts/test.sh` | Connectivity verify |

## Environment

| Variable | Default | Purpose |
|----------|---------|---------|
| `BURP_MCP_WINDOWS_HOST` | probed (`127.0.0.1` or gateway) | **TCP connect** address (not the HTTP Host) |
| `BURP_MCP_PORT` | `9876` | Burp MCP port |
| `BURP_MCP_HOST_HEADER` | `127.0.0.1:9876` | Required `Host` header |
| `BURP_MCP_ORIGIN` | `http://127.0.0.1:9876` | Required `Origin` |
| `BURP_MCP_PYTHON` | `.venv/bin/python` | Override Python |
| `BURP_POLICY_PATH` | (cwd under `projects/<target>/`) | Explicit path to `policy.yml` |
| `BURP_ALLOW_DESTRUCTIVE` | unset | Unlock destructive paths |
| `BURP_LOG_DEBUG` | unset | `1` → verbose setup traces |

## Verify

```bash
./scripts/setup/python.sh
./scripts/setup/env.sh --write -y
./scripts/check.sh
./scripts/test.sh
# NAT firewall (WSL only): ./scripts/setup/wsl/mcp-firewall.sh --diagnose
```

Reload MCP in Cursor after changes.
