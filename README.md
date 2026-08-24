# Burp Suite MCP (WSL + Cursor)

Project-local setup for using the [PortSwigger Burp MCP extension](https://portswigger.net/bappstore/9952290f04ed4f628e624d0aa9dccebc) from Cursor on WSL while Burp runs on Windows.

## Quick start

```bash
./scripts/help.sh                 # platform-aware guide for this machine
./scripts/setup/setup.sh          # env detect → .venv → optional IDE MCP / Burp home
./scripts/setup/burp/main.sh --check   # verify Windows Burp home (jar/exe + runners)
./scripts/setup/env.sh --check    # verify local.env + TCP to Burp MCP
./scripts/test.sh                 # full Burp MCP diagnostic
```

Reload MCP in **Settings → Tools & MCP** after setup.

Policy loads from `projects/<target>/config/policy.yml` when that folder is the Cursor cwd (optional `BURP_POLICY_PATH`). There is no `BURP_PROJECT` env pin.

`setup.sh` writes `config/local.env` with a probed MCP **TCP connect** host and port. Under **mirrored** WSL that is usually `127.0.0.1` when reachable; under classic **NAT** it is the WSL gateway IP when localhost is unreachable. HTTP Host/Origin always stay `127.0.0.1:port`. Burp Suite runs on Windows with the official MCP extension.

NAT may need a scoped Windows Firewall allow (owned rule `BurpSuite-MCP-WSL`, `LocalAddress=Any`). WSL helpers live under `scripts/setup/wsl/` (shim: `scripts/setup/mcp-firewall.sh`). Diagnose/repair:

```bash
./scripts/setup/wsl/mcp-firewall.sh --diagnose
./scripts/setup/env.sh --fix-firewall
```

**You** must: install/enable Burp’s MCP extension and set server host to **`0.0.0.0`**. To edit Advanced → Server later, **disable** the extension first, change host/port, then re-enable.

Do not treat switching to mirrored networking as the default fix; it is only an optional alternative.

Windows Burp home (default `%USERPROFILE%\BurpSuite`, or `--burp-home` / `BURP_HOME`): `./scripts/setup/burp/main.sh -y` fetches the latest Desktop JAR from PortSwigger into staging if needed, copies it into Burp home, builds/copies `burploader.jar`, writes runners + desktop shortcut, and verifies. Upgrade with `--force -y`. Prune old staged jars with `./scripts/clean.sh --include-staging` (keeps newest). Manual drop under `scripts/setup/platforms/staging/burp/` or Burp home still works. Use forward slashes: `BURP_HOME=C:/Users/you/BurpSuite`.

Share a portable copy (core + `projects/_template`, no private hunts): `./scripts/share.sh --help`.

Platform packs: `scripts/setup/platforms/{windows,unix,staging}` — one `burp/` orchestrator for WSL, Windows, macOS, and Linux.

## Layout

```
BurpSuite/
├── .cursor/mcp.json     # ${workspaceFolder}/core/mcp.sh
├── core/                # bridge, policy, MCP entry
├── config/              # local.env.example
├── requirements.txt
├── scripts/setup/       # env, python, mcp, WSL net/firewall, burp/
├── maintainer/          # systems, agents, shipped
└── projects/<target>/   # per-target hunts
```

See [maintainer/systems/core/layout.md](maintainer/systems/core/layout.md).

## Security testing projects

[projects/README.md](./projects/README.md) — layout + `_template`. Local hunt inventory: [projects/ACTIVE.md](./projects/ACTIVE.md) (not packed by `share.sh`).

Maintainer docs: [maintainer/README.md](./maintainer/README.md)

## Prerequisites

1. Burp Suite with MCP extension enabled
2. Burp MCP reachable from WSL (`127.0.0.1` if mirrored/reachable, else gateway — `./scripts/setup/env.sh --check`). Burp MCP host **`0.0.0.0`**. NAT firewall: `./scripts/setup/wsl/mcp-firewall.sh --diagnose`
3. Python 3.10+ (repo creates `.venv` via setup)

## Cursor MCP config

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

Or run `./scripts/setup/mcp.sh` interactively, or `./scripts/setup/mcp.sh --all -y` for all detected targets.

Detect targets: `./scripts/setup/mcp.sh --list` (Cursor, Codex, Claude, Windsurf, …).

## Environment

| Variable | Default | Purpose |
|----------|---------|---------|
| `BURP_MCP_PYTHON` | `.venv/bin/python` | Override Python for MCP bridge |
| `BURP_MCP_WINDOWS_HOST` | probed (`127.0.0.1` or gateway) | **TCP connect** host from WSL (not HTTP Host) |
| `BURP_MCP_PORT` | `9876` | MCP port |
| `BURP_ALLOW_DESTRUCTIVE` | unset | Unlock destructive HTTP in policy |
| `BURP_LOG_DEBUG` | unset | `1` → verbose setup/firewall traces |

Generate overrides: `./scripts/setup/env.sh --write -y` (or copy `config/local.env.example` → `config/local.env`). Verify: `./scripts/setup/env.sh --check`.

**Policy** is per hunt: `projects/<target>/config/policy.yml`. Scripts pass `--project-root`; the MCP bridge picks it up from cwd under `projects/<target>/`. No need to pin a project name in `local.env`.

## Portability

This repo has **no hardcoded clone path or username**. All scripts discover the repo root via marker files (`requirements.txt`, `core/mcp.sh`, `core/bridge.py`).

- **Cursor (repo):** `${workspaceFolder}/core/mcp.sh` — moves with the workspace
- **Codex / Claude / user configs:** absolute path to `core/mcp.sh` — re-run after moving the repo:

```bash
./scripts/setup/mcp.sh --all -y
```

Verify before sharing or committing infra changes:

```bash
./scripts/verify-portable.sh
./scripts/smoke.sh
```

## Verify

```bash
./scripts/check.sh
./scripts/test.sh
./scripts/policy_test.sh
./scripts/smoke.sh
./scripts/clean.sh --dry-run
./scripts/clean.sh --include-codebase --include-captures --dry-run
./scripts/setup/mcp.sh --list   # IDE/CLI MCP targets (Codex, Cursor, …)
```

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| Streamable HTTP error | Use `command` mode with `core/mcp.sh` |
| No Python | `./scripts/setup/python.sh` |
| 0 tools | Reload MCP; confirm `./scripts/test.sh` |
