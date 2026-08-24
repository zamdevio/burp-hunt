# Git

Two git layers — do not mix:

| Layer | Path | Tracks |
|-------|------|--------|
| **Kit repo** | Repo root | `core/`, `scripts/`, `config/`, `maintainer/`, `.cursor/`, `projects/README.md`, `projects/_template/` |
| **Hunt repo** | `projects/<target>/` | That engagement only (docs, scripts, tools, reports) |

Real hunts are **gitignored** in the kit repo. Each hunt has its own `.git/` and optional remote. `_template` is part of the kit (not a separate repo).

## Default

- **Do not commit unless the user asks**, or you finish a coherent durable chunk and **recommend** a commit (ask if unsure).
- Never update git config, never force-push, never `--no-verify`, never amend unless the user explicitly wants it and the amend rules allow it.
- Hunt work → commit inside `projects/<target>/`. Kit / MCP / maintainer → commit at repo root.

## Commit in a hunt repo (durable)

Safe and worth recovering:

- `reports/*.md` (redact tokens first)
- Scripts, tools, `docs/`, `README.md`, `config/env.example`, `config/policy.yml`
- `logs/README.md` only (not run folders)

Prefer conventional messages scoped to the target: `docs:`, `feat:`, `fix:`, `feat(<short-name>):`.

## Commit in the kit repo

- `maintainer/` playbooks, phases, shipped notes, systems
- `.cursor/rules/` and `.cursor/mcp.json` (no secrets)
- `projects/_template/` skeleton updates
- `projects/README.md` (not `ACTIVE.md` — local inventory, gitignored via `projects/**`)

Prefer: `feat(setup):`, `feat(share):`, `docs:`, `fix:`, `refactor:`.

## Never commit (either repo)

- `config/secrets.env` or any real passwords/tokens
- Live session cookies, API keys, Bearer tokens in reports or scripts
- `sessions/`
- `logs/**` run folders (`manifest.json`, `*.log`, `capture/`)
- `codebase/`
- `.env`, private keys, customer data dumps

If a report needs a token for repro, redact and describe where a tester gets a fresh session (`login.sh`).

## New hunt

```bash
cp -a projects/_template projects/<target>
cd projects/<target> && git init
# copy .gitignore already in tree from _template; fill secrets.env locally
```

Add a row to `projects/ACTIVE.md` (kit-local, not in kit git).

## When to recommend a commit

**Hunt:** new/updated report, working script, scope/roadmap docs.

**Kit:** agent/rules/maintainer changes, `_template` or share-script updates meant for portable zip-share.

Skip commits for: exploratory edits, failed experiments, local log runs, secrets-only files.

## Recovery mindset

Kit clones get MCP wiring + skeleton. Hunt clones get scripts + reports for one target. Script evidence stays local under `logs/<RUN_ID>/`; the write-up in `reports/` is what must survive.

After durable work: `git status` in the right repo → show what would be committed → wait for user OK (unless they already said to commit).
