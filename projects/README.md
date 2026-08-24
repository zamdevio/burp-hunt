# Burp Projects

This directory holds **per-target security testing workspaces**. Each real hunt is its **own git repository** (`projects/<target>/.git`). The **kit repo** at the workspace root tracks only [`README.md`](./README.md) and [`_template/`](./_template/) here — not your engagements. Meta docs live in [`../maintainer/`](../maintainer/).

**Skeleton:** copy [`_template/`](./_template/) (leading `_` = meta, not a hunt). Safe to share; see [`../scripts/share.sh`](../scripts/share.sh). After copy: `cd projects/<target> && git init`.

**Local inventory** of active hunts (not in kit git): [`ACTIVE.md`](./ACTIVE.md).

Git policy: [`../maintainer/agents/git.md`](../maintainer/agents/git.md).

## Why this layout

Bug hunts and regression checks should be **repeatable** — by you, by another tester, or by an agent in Cursor with Burp MCP. A consistent tree makes it obvious where scope, credentials, scripts, and findings live.

## Standard per-project layout

```
projects/<target>/
├── README.md           # Scope, targets, quick start, current status
├── config/
│   ├── env.example     # Non-secret defaults (base URLs, test user email)
│   ├── policy.yml      # Machine RoE for Burp MCP
│   └── secrets.env     # Real creds — gitignored; copy from env.example
├── docs/
│   ├── scope.md        # In/out of scope, rules of engagement
│   ├── roadmap.md      # Next work — ranked tasks, exit criteria
│   └── …               # OpenAPI, routes, target-specific notes
├── scripts/
│   ├── login.sh        # Obtain session cookie / token
│   ├── smoke.sh        # Fast sanity checks
│   └── checklist.sh    # Orchestrates a full pass (calls other scripts)
├── tools/
│   └── *.py            # Helpers (parse OpenAPI, diff routes, batch probes)
├── logs/
│   └── YYYY-MM-DDTHHMMSSZ/   # One RUN_ID per script orchestration (gitignored)
│       ├── manifest.json
│       ├── *.log
│       └── capture/          # raw bodies
├── reports/
│   └── YYYY-MM-DD-*.md # Dated findings (committed; link run_id in frontmatter)
└── sessions/           # gitignored auth cookies / tokens
```

See [`../maintainer/systems/projects/logging.md`](../maintainer/systems/projects/logging.md) for RUN_ID rules and git policy.

### Directory roles

| Path | Purpose |
|------|---------|
| `config/` | Environment and credentials. **Never commit `secrets.env`.** |
| `docs/` | Static reference: scope, **roadmap** (next work), OpenAPI, architecture notes. |
| `scripts/` | Shell entrypoints agents and humans run the same way. Shared helpers in `scripts/lib/common.sh`. All scripts support `-h` / `--help`. |
| `tools/` | Python helpers; respect `LOG_DIR` / `RUN_ID` env when writing captures. |
| `logs/` | Script-run evidence — **local only** (regeneratable; gitignored except README). |
| `reports/` | Agent/human write-ups: findings, severity, repro, status. |
| `sessions/` | Auth material (not in git). |

## New hunt

```bash
cp -a projects/_template projects/<target>
cd projects/<target> && git init
# edit README, config/policy.yml, docs/*, config/secrets.env
# add a row to ACTIVE.md (local inventory)
```

Open `projects/<target>/` in Cursor so MCP loads that folder’s `policy.yml` (no env pin).

## Agent / manual workflow

1. Read `projects/<target>/README.md`, `docs/scope.md`, and `docs/roadmap.md`.
2. Copy `config/env.example` → `config/secrets.env` and fill credentials locally.
3. Refresh API docs if needed.
4. Run login / smoke / checklist (see that project’s README).
5. Use **Burp MCP** for manual probes; log results in `reports/` with `run_id` frontmatter.
6. Script output lands in `logs/<RUN_ID>/` — reference that path from the report; tick roadmap items when done.

## Burp MCP from this repo

Project-local MCP: `.cursor/mcp.json` → `core/mcp.sh` → `core/bridge.py` → Burp on Windows.

Ensure Burp auto-approved targets include the project's hostnames before sending traffic.

## Share without private hunts

```bash
./scripts/share.sh --dry-run          # core + _template only (no ACTIVE.md, no hunts)
./scripts/share.sh                    # → ./BurpSuite-share.zip (gitignored)
./scripts/share.sh --project mytarget # one hunt (still skips sessions/logs/codebase/secrets)
```
