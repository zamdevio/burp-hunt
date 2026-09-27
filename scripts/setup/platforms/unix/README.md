# Unix launcher pack (macOS / Linux)

| Path | Role |
|------|------|
| `burpsuite.sh.tmpl` | `java -jar burploader.jar` (+ project-file flags/env) |

Written to `$HOME/BurpSuite/burpsuite.sh` (or `BURP_HOME`) by `burp/main.sh` when host is `macos` or `linux`.

## Project file

Runners accept short/long flags and env; **burploader** resolves relative paths under Burp home and verifies the file exists (one check for all platforms).

```bash
./burpsuite.sh --project-file Projects/cepatedge.burp
./burpsuite.sh -p /home/box/BurpSuite/Projects/cepatedge.burp
BURPSUITE_PROJECT_FILE=Projects/cepatedge.burp ./burpsuite.sh
```

`BURP_PROJECT_FILE` remains a compat alias. Missing project file → loader exits with `[ERR]`.

Loader sources live under `../windows/loader/` (shared); build with local JDK 17–21.
