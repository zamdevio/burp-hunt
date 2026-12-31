# Burp Suite MCP — WSL + Cursor kit

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](./LICENSE)
[![Python 3.10+](https://img.shields.io/badge/Python-3.10%2B-blue.svg)](https://www.python.org/)
[![Platform: WSL/Windows/macOS/Linux](https://img.shields.io/badge/Platform-WSL%20%7C%20Windows%20%7C%20macOS%20%7C%20Linux-lightgrey.svg)](#)

Project-local setup for driving the [PortSwigger Burp Suite MCP extension](https://portswigger.net/bappstore/9952290f04ed4f628e624d0aa9dccebc) from Cursor (and other MCP hosts) while Burp runs on Windows — including the WSL/Windows networking, firewall, and Burp-launcher glue that makes it actually work.

> **Authorized use only.** This kit is for security testing you are authorized to perform. It also ships an optional Burp loader/keygen for running Burp Suite Professional locally — use it only where you hold a valid license or are otherwise permitted. You are responsible for complying with PortSwigger's terms and applicable law.

## Features

- **MCP bridge** (`core/bridge.py`) — stdio ↔ Burp's SSE MCP, with a per-hunt **policy engine** that gates destructive HTTP.
- **One-command setup** — env detection, `.venv`, MCP client config for Cursor/Codex/Claude/Windsurf, and Burp-home runners.
- **WSL-friendly networking** — probes mirrored vs. NAT, writes the right TCP-connect host, and ships a scoped Windows Firewall repair.
- **Burp launcher** — fetches/installs the Desktop JAR, builds `burploader.jar`, writes platform runners + desktop shortcut, and verifies.
- **Per-target workspaces** — `projects/<target>/` with scope, policy, scripts, reports; hunts stay in their own git repos.
- **Portable by design** — no hardcoded clone paths or usernames; verified by `scripts/verify-portable.sh`.

## Quick start

```bash
./scripts/help.sh                 # platform-aware guide for this machine
./scripts/setup/setup.sh          # env detect → .venv → optional IDE MCP / Burp home
./scripts/setup/burp/main.sh --check   # verify Windows Burp home (jar/exe + runners)
./scripts/setup/env.sh --check    # verify local.env + TCP to Burp MCP
./scripts/test.sh                 # full Burp MCP diagnostic
```

Reload MCP in **Settings → Tools & MCP** after setup.

## Prerequisites

1. **Burp Suite** with the MCP extension enabled (host set to `0.0.0.0`).
2. Burp MCP reachable from your environment (`127.0.0.1` if mirrored/reachable, else the WSL gateway — check with `./scripts/setup/env.sh --check`).
3. **Python 3.10+** (the repo creates `.venv` via setup).

## How it works

```
Cursor ─stdio─► core/mcp.sh ─► core/bridge.py ─SSE─► Burp MCP (Windows) ─► Burp
                                      │
                                      └─ policy engine (projects/<target>/config/policy.yml)
```

- Policy loads from `projects/<target>/config/policy.yml` when that folder is the Cursor cwd (optional `BURP_POLICY_PATH`). There is **no** `BURP_PROJECT` env pin.
- `setup.sh` writes `config/local.env` with a probed MCP **TCP connect** host/port. Under mirrored WSL that is usually `127.0.0.1`; under classic NAT it is the WSL gateway IP. HTTP Host/Origin always stay `127.0.0.1:port`.

### NAT / firewall

NAT may need a scoped Windows Firewall allow (owned rule `BurpSuite-MCP-WSL`, `LocalAddress=Any`). Helpers live under `scripts/setup/wsl/` (shim: `scripts/setup/mcp-firewall.sh`):

```bash
./scripts/setup/wsl/mcp-firewall.sh --diagnose
./scripts/setup/env.sh --fix-firewall
```

**You** must install/enable Burp's MCP extension and set the server host to `0.0.0.0`. To edit **Advanced → Server** later, disable the extension first, change host/port, then re-enable. Switching to mirrored networking is only an optional alternative, not the default fix.

### Burp home (Windows)

Default `%USERPROFILE%\BurpSuite` (override with `--burp-home` / `BURP_HOME`):

```bash
./scripts/setup/burp/main.sh -y          # fetch latest Desktop JAR, build loader, write runners + shortcut, verify
./scripts/setup/burp/main.sh --force -y   # upgrade
./scripts/clean.sh --include-staging      # prune old staged jars (keeps newest)
```

Manual drop under `scripts/setup/platforms/staging/burp/` or the Burp home still works. Use forward slashes: `BURP_HOME=C:/Users/you/BurpSuite`.

## Cursor MCP config

`.cursor/mcp.json` (already in repo):

```json
{
  "mcpServers": {
    "burp": {
      "command": "${workspaceFolder}/core/mcp.sh",
      "args": []
    }
  }
}
```

Or run `./scripts/setup/mcp.sh` interactively, or `./scripts/setup/mcp.sh --all -y` for all detected targets. List targets: `./scripts/setup/mcp.sh --list` (Cursor, Codex, Claude, Windsurf, …).

## Environment variables

| Variable | Default | Purpose |
|----------|---------|---------|
| `BURP_MCP_PYTHON` | `.venv/bin/python` | Override Python for the MCP bridge |
| `BURP_MCP_WINDOWS_HOST` | probed (`127.0.0.1` or gateway) | **TCP connect** host from WSL (not HTTP Host) |
| `BURP_MCP_PORT` | `9876` | MCP port |
| `BURP_ALLOW_DESTRUCTIVE` | unset | Unlock destructive HTTP in policy |
| `BURP_LOG_DEBUG` | unset | `1` → verbose setup/firewall traces |
| `BURP_HOME` | `%USERPROFILE%\BurpSuite` | Windows Burp install dir |
| `BURP_POLICY_PATH` | unset | Override policy file location |

Generate overrides: `./scripts/setup/env.sh --write -y` (or copy `config/local.env.example` → `config/local.env`). Verify: `./scripts/setup/env.sh --check`.

## Layout

```
BurpSuite/
├── .cursor/mcp.json     # ${workspaceFolder}/core/mcp.sh
├── core/                # bridge, policy, MCP entry
├── config/              # local.env.example
├── requirements.txt
├── scripts/             # setup, verify, share, clean
├── maintainer/          # systems, agents, shipped docs
└── projects/<target>/   # per-target hunts (separate git repos)
```

See [maintainer/systems/core/layout.md](maintainer/systems/core/layout.md).

## Security testing projects

[projects/README.md](./projects/README.md) — layout + `_template`. Local hunt inventory: `projects/ACTIVE.md` (gitignored, never packed).

Start a new hunt:

```bash
cp -a projects/_template projects/<target>
cd projects/<target> && git init
```

Open `projects/<target>/` in Cursor so MCP loads that folder's `policy.yml`.

## Sharing a portable copy

```bash
./scripts/share.sh --help
./scripts/share.sh                 # core + _template only (no private hunts)
./scripts/share.sh --project NAME  # include one hunt (skips sessions/logs/secrets)
```

## Portability

This repo has **no hardcoded clone path or username**. All scripts discover the repo root via marker files (`requirements.txt`, `core/mcp.sh`, `core/bridge.py`).

- **Cursor (repo):** `${workspaceFolder}/core/mcp.sh` — moves with the workspace.
- Verify: `./scripts/verify-portable.sh`.

## Maintainer docs

[maintainer/README.md](./maintainer/README.md) — systems, agents, phases, shipped work.

## License

[MIT](./LICENSE) — see `LICENSE`. Security tooling provided as-is; you are responsible for authorized use.