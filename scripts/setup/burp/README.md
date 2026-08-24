# Burp home wiring (split modules)

Entry:

```bash
./scripts/setup/burp/main.sh [options]
```

Also: `./scripts/setup/setup.sh --burp -y`

| File | Role |
|------|------|
| `main.sh` | CLI parse + dispatch |
| `common.sh` | Paths (`platforms/`), flags, Java guidance |
| `home.sh` | Resolve home, jar/exe/java, inventory |
| `jar.sh` | Fetch Desktop jar from PortSwigger → staging → Burp home |
| `verify.sh` | `--check` + post-install verify |
| `loader.sh` | Build/copy `burploader.jar` from `../platforms/windows/loader/` |
| `write.sh` | Launchers / icon / shortcut / `.burp.config.ini` / `local.env` |
| `install.sh` | Staging copy → confirm → write → verify |

Cold clone:

```bash
./scripts/setup/burp/main.sh --fetch-jar -y   # → platforms/staging/burp/
./scripts/setup/burp/main.sh -y
# upgrade home jar + rewire:
./scripts/setup/burp/main.sh --force -y
# drop older staged jars (keeps newest):
./scripts/clean.sh --include-staging -y
```

Platform packs: [`../platforms/`](../platforms/).

- **WSL / Windows:** bat + vbs + desktop shortcut  
- **macOS / Linux:** `burpsuite.sh`  
- Launch: `java -jar burploader.jar` (KeygenForm; `.burp.config.ini`)

`BURP_HOME` on Windows must use forward slashes in `local.env` (`C:/Users/...`).
