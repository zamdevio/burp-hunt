# Burp MCP

Cursor ↔ Burp for this workspace.

## Chain

`.cursor/mcp.json` → `core/mcp.sh` → `core/bridge.py` → Burp SSE on Windows

Server id is usually `project-0-BurpSuite-burp`. Discover tools with `GetMcpTools` before calling.

## Before traffic

- [ ] Burp running, MCP enabled
- [ ] `./scripts/setup/python.sh` (first time)
- [ ] `./scripts/check.sh` (and `./scripts/test.sh`) pass
- [ ] NAT WSL: if TCP to gateway fails → `./scripts/setup/wsl/mcp-firewall.sh --diagnose`
- [ ] Burp MCP host is `0.0.0.0` (disable extension before editing Advanced → Server)
- [ ] Open `projects/<target>/` in Cursor ([policy.md](./policy.md)) — policy loads from cwd
- [ ] Target hostnames auto-approved in Burp

## Useful tools

| Tool | Use |
|------|-----|
| `send_http1_request` | Raw HTTP/1.1 |
| `create_repeater_tab` | Hand off to Repeater |
| `get_proxy_http_history` / `_regex` | Recon from browser traffic |
| `url_encode` / `url_decode` | Payloads |

## Hunt loop

1. Automated scripts → `projects/<target>/logs/<RUN_ID>/`
2. Reproduce via MCP or Repeater
3. Write `projects/<target>/reports/` (link `run_id` in frontmatter)

## Troubleshoot

| Issue | Fix |
|-------|-----|
| Streamable HTTP error | Use `command` bridge — `${workspaceFolder}/core/mcp.sh` |
| 403 from bridge | Host/Origin — see `core/bridge.py` env (must be `127.0.0.1:port`) |
| WSL TCP to gateway fails (NAT) | `./scripts/check.sh` (read-only classify) → `./scripts/setup/env.sh --fix-firewall` |
| Policy blocked | [policy.md](./policy.md); check `config/policy.yml` |
| 0 tools | Reload MCP; run `./scripts/setup/mcp.sh` |

## Start Burp (project file)

Use the Burp-home runners (not ad-hoc java one-liners when the runner exists):

```bash
/home/box/BurpSuite/burpsuite.sh --project-file Projects/cepatedge.burp
# or absolute:
/home/box/BurpSuite/burpsuite.sh -p /home/box/BurpSuite/Projects/cepatedge.burp
```

Windows/WSL: `burpsuite.bat --project-file Projects\cepatedge.burp` (hidden.vbs forwards args).

Env: `BURPSUITE_PROJECT_FILE` (compat `BURP_PROJECT_FILE`). Loader resolves + verifies the file exists before launching Burp.

Do not disturb the private loader stack (`burploader.jar` / KeygenForm). After MCP listens on `9876`, restart the `burp` connector.
