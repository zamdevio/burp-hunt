# Platform packs for Burp install + launchers

Shared orchestrator: [`../burp/`](../burp/) (`main.sh`).

| Path | Role |
|------|------|
| `windows/` | Bat/vbs/icon + `loader/` (KeygenForm). Used on **WSL** and pure **Windows**. |
| `unix/` | `burpsuite.sh.tmpl` for **macOS** / **Linux**. |
| `staging/burp/` | PortSwigger fetch (`--fetch-jar`) or manual `burpsuite_*.jar` (gitignored). |

Host detection: `burp_host_platform` in [`../lib.sh`](../lib.sh) → `wsl` | `windows` | `macos` | `linux`.

WSL is not a separate pack — it uses `windows/` artifacts on the Windows filesystem and builds the loader with WSL `javac`.

WSL networking / NAT firewall helpers: [`../wsl/`](../wsl/) (`net.sh`, `firewall.sh`, `mcp-firewall.sh`, `mcp-firewall.ps1`).
