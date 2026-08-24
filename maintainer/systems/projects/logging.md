# Project logging & reports

In-repo tracking replaces `/tmp/burp/`. Each hunt keeps **evidence** (`logs/`) separate from **narrative** (`reports/`).

## Directory roles

| Path | Writer | Contents | Git |
|------|--------|----------|-----|
| `logs/<RUN_ID>/` | Scripts | `manifest.json`, `*.log`, `capture/` | **no** (local / regeneratable) |
| `logs/README.md` | Docs | Layout notes | yes |
| `reports/` | Agent / human | Findings, impact, retest status | yes (redacted) |
| `sessions/` | `login.sh`, tools | Cookies, login JSON | no |

## RUN_ID

```
YYYY-MM-DDTHHMMSSZ
```

Example: `2026-07-21T143812Z`

- Created by orchestrator scripts at run start
- Exported as `<TARGET>_RUN_ID` and `<TARGET>_LOG_DIR` (e.g. `CE_RUN_ID`, `CE_LOG_DIR`)
- Sub-scripts check `LOG_DIR` — reuse if set, else allocate a new run

## Typical run folder

```
logs/2026-07-21T143812Z/
├── manifest.json
├── smoke.log
├── lfi-probe.log
└── capture/
    ├── lfi-etc_passwd.bin
    └── brutal-results.json
```

## Report frontmatter

```yaml
---
run_id: 2026-07-21T143812Z
logs: ../logs/2026-07-21T143812Z/
severity: high
status: open
---
```

`logs:` is a **local** path reference for whoever has the run on disk — it is not required to exist in git.

## Shell helpers

Each project's `scripts/lib/common.sh` exposes (with project prefix):

- `*_run_id_new` — generate RUN_ID
- `*_begin_run` — set/export RUN_ID + LOG_DIR, mkdir capture/, refresh `logs/latest`
- `*_capture_path NAME` — `logs/<RUN_ID>/capture/NAME`
- `*_session_path NAME` — `sessions/NAME`

## Cleanup

```bash
./scripts/clean.sh --project <target> --include-logs -y
# or
rm -rf projects/<target>/logs/<RUN_ID>
```

Never commit `sessions/`, `codebase/`, or anything under `logs/` except `logs/README.md`.
