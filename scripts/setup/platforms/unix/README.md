# Unix launcher pack (macOS / Linux)

| Path | Role |
|------|------|
| `burpsuite.sh.tmpl` | `java -jar burploader.jar` (+ optional `--project-file`) |

Written to `$HOME/BurpSuite/burpsuite.sh` (or `BURP_HOME`) by `burp/main.sh` when host is `macos` or `linux`.

## Project file

```bash
./burpsuite.sh --project-file Projects/cepatedge.burp
./burpsuite.sh -p /home/box/BurpSuite/Projects/cepatedge.burp
BURP_PROJECT_FILE=Projects/cepatedge.burp ./burpsuite.sh
```

Relative paths resolve against Burp home (script directory). Absolute / drive-letter paths are used as-is. Burp creates the `.burp` file if missing.

Loader sources still live under `../windows/loader/` (shared); build with local JDK 17–21.
