# Develop

Grow and maintain this repo. Keep the tree compact.

## Layout (do not mix)

| Layer | Owns |
|-------|------|
| Repo root | Core runtime (`core/`), setup scripts, `config/`, `.cursor/` |
| `maintainer/` | Systems, agents, shipped — **not** hunt findings or target names |
| `projects/<name>/` | Everything for one target: docs, config, scripts, tools, logs, reports |

## Add a project

1. Scaffold: `cp -a projects/_template projects/<name>/`
2. Row in `projects/README.md`
3. Fill `config/env.example` (no secrets) + `config/secrets.env` locally
4. `config/policy.yml` — [../systems/core/policy.md](../systems/core/policy.md)
5. `docs/scope.md` + `docs/roadmap.md` (+ surfaces/routes as needed)
6. Optional: note the workspace pattern in [../shipped/projects/workspace.md](../shipped/projects/workspace.md) only if the **pattern** changed (not per-target shipped docs)

Scripts: `-h`/`--help`, shared `scripts/lib/common.sh`, runs under `logs/<RUN_ID>/`.  
Python tools: `argparse --help`, large output under `logs/<RUN_ID>/capture/`.

See [../systems/projects/logging.md](../systems/projects/logging.md).

## Bridge / MCP changes

1. Read [../systems/core/bridge.md](../systems/core/bridge.md)
2. `./scripts/setup/python.sh` then `./scripts/test.sh`
3. Update system doc + [../shipped/core/](../shipped/core/)

## First-time setup (portable)

```bash
./scripts/setup/setup.sh
# hand off without private hunts:
./scripts/share.sh
```

## Cleanup (recommend when messy)

Agents should **propose a cleanup** when any of these show up:

- Target-specific names leaking into `maintainer/`
- Duplicate docs that overlap rules/agents
- Scratch outside `maintainer/temp/` or project `logs/`
- Dead scripts, stale OpenAPI, empty placeholder dirs
- Root clutter that belongs under `projects/<name>/` or `core/`

Prefer small tidy commits over big rewrites. Ask before deleting anything that might still be useful.
