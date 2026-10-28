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

When the default home would be the repo itself (repo cloned to `~/BurpSuite`),
runtime files are moved to a gitignored subdir so the jar/loader/runners never
pollute the repo tree: `~/BurpSuite/app` (see `BURP_HOME_SUBDIR` in
`config/local.env.example`). `-y` auto-picks it, interactive mode asks, and the
choice is persisted as `BURP_HOME` in `config/local.env`.

Java / loader builds:

- `main.sh` pre-checks a local JDK 17–21 (`javac`) before building
  `burploader.jar`. `-y` auto-provisions via mise (`mise use -g java@21`)
  when available; interactive mode asks; no TTY only prints guidance and
  continues (the build then reports if javac is still missing).
- The generated launchers (`burpsuite.sh`, `burpsuite.bat`) auto-detect a
  JDK 17–21 at **runtime** and prefer major 21, scanning env vars
  (`BURP_JAVA`/`JAVA_HOME`), PATH, mise, system JDKs (Linux `/usr/lib/jvm`,
  macOS JVMs, Windows Program Files), and `update-alternatives` — so multiple
  installed JDKs are handled and unsupported majors (e.g. 25) are skipped when
  a supported one exists. The resolved JDK is passed to the loader via
  `BURP_JAVA` so Burp launches with the same one.

Launchers / process management:

- **macOS/Linux** — `burpsuite.sh` is a small process manager:
  `./burpsuite.sh [run|--gui|status|stop|restart|logs]`. `run` (default)
  backgrounds the loader (single instance; `--new` for more) and records PIDs
  in `.burpsuite.pid` / `.burpsuite.pids` + output in `.burpsuite.log`.
  `status`/`stop`/`logs` manage those and the Burp JVM it spawns. `main.sh`
  also writes `~/.local/share/applications/BurpSuite.desktop` (`--gui` = silent
  launch; errors pop a zenity/kdialog/notify dialog since there is no terminal).
- **Windows** — `burpsuite.bat status|stop` use PowerShell to find/stop the
  loader + Burp JVMs; the existing hidden-vbs shortcut already gives a silent
  desktop entry.
