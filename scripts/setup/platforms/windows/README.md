# Windows launcher pack

Templates + loader for Burp on **Windows** (including when driven from **WSL**).

| Path | Role |
|------|------|
| `burpsuite.bat.tmpl` | `java -jar burploader.jar` (KeygenForm) |
| `burpsuite-exe.bat.tmpl` | Official `.exe` launcher |
| `burpsuite-hidden.vbs` | Hidden-console wrapper |
| `icon.ico` | Desktop shortcut icon |
| `loader/` | Source + `build.sh` for `burploader.jar` |

Jar staging lives in [`../staging/burp/`](../staging/burp/).

WSL NAT → Burp MCP firewall helper lives in [`../../wsl/`](../../wsl/) (`mcp-firewall.ps1` + CLI).

Runtime destination (created by `burp/main.sh`):

```
%USERPROFILE%\BurpSuite\   # or BURP_HOME / --burp-home
  burpsuite_pro_*.jar
  burploader.jar
  .burp.config.ini
  icon.ico
  burpsuite.bat
  burpsuite-hidden.vbs
```
