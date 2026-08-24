# WSL networking + firewall helpers

WSL-only pieces for connecting Cursor (in WSL) to Burp MCP (on Windows).

| Path | Role |
|------|------|
| `net.sh` | Gateway, NAT subnet, `.wslconfig` networkingMode (sourced) |
| `firewall.sh` | Diagnose classifiers + Burp MCP server checklist (sourced) |
| `mcp-firewall.sh` | CLI: `--diagnose` / `--whatif` / `--apply` |
| `mcp-firewall.ps1` | Windows helper: owned rule `BurpSuite-MCP-WSL` |

## Owned firewall rule

One name only: **`BurpSuite-MCP-WSL`**

- Inbound Allow TCP on MCP port (default `9876`)
- `LocalAddress = Any` (gateway-only LocalAddress is often `NotApplicable` on WSL NAT)
- `RemoteAddress =` current WSL NAT CIDR
- `--apply` also removes legacy troubleshooting rules (`*-HostAny`, `*-vEth`, `*-HyperV`)

## Modes

| Mode | Connect target | Firewall |
|------|----------------|----------|
| `nat` | WSL gateway when localhost unreachable | Owned host rule usually required |
| `mirrored` | Prefer `127.0.0.1` | Rule optional; apply mainly cleans legacy |

## Burp (manual — scripts cannot set this)

1. Install + enable the PortSwigger MCP extension.
2. Set MCP server host to **`0.0.0.0`** (works for NAT and mirrored).
3. To edit Advanced → Server: **disable** the MCP extension first, change host/port, re-enable.

## Commands

```bash
./scripts/setup/wsl/mcp-firewall.sh --diagnose
./scripts/setup/wsl/mcp-firewall.sh --apply --elevate -y
./scripts/setup/env.sh --fix-firewall
```

Back-compat shim: `./scripts/setup/mcp-firewall.sh` → `wsl/mcp-firewall.sh`.
