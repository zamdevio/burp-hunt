# Bug hunt

Black-box testing against a deployed target in `projects/<target>/`.

## Start

1. `projects/<target>/README.md` — URLs, scripts, status  
2. `projects/<target>/docs/scope.md` — in/out of scope  
3. `projects/<target>/docs/roadmap.md` — next ranked work / exit criteria  
4. `projects/<target>/config/policy.yml` — enforced hosts/actions ([policy.md](./policy.md))  
5. `projects/<target>/reports/` — avoid duplicate findings  

Active targets are listed only in [`projects/README.md`](../../projects/README.md) (not duplicated here).

## New hunt

```bash
cp -a projects/_template projects/<target>
# edit README, config/policy.yml, docs/*, config/secrets.env
```

## Run ladder

```bash
cd projects/<target>
cp config/env.example config/secrets.env   # local only; never commit

# Prefer that project's README quick start (layouts differ).
./scripts/login.sh                         # when present
./scripts/smoke.sh
./scripts/checklist.sh
```

Runs land in `logs/<RUN_ID>/` (local). Summaries go in `reports/` with matching `run_id` in frontmatter when applicable.

## Burp MCP

See [burpmcp.md](./burpmcp.md). Open `projects/<target>/` in Cursor so policy loads from cwd. After login, use the target’s session format (cookie vs bearer — read that project’s README).

## Findings

Write `projects/<target>/reports/YYYY-MM-DD-<slug>.md`:

```yaml
---
run_id: YYYY-MM-DDTHHMMSSZ   # optional — links to local logs/<RUN_ID>/
logs: ../logs/YYYY-MM-DDTHHMMSSZ/
severity: high
status: open
---
```

Update `docs/roadmap.md` checkboxes when a next-item is done.

## Never

- Commit credentials, live tokens, `sessions/`, `codebase/`, or `logs/` run folders
- Put target names or findings into `maintainer/` (keep hunts under `projects/`)
- Destructive production changes without policy unlock + explicit authorization
