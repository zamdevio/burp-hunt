# Maintainer

Internal docs for **building and operating** this repo — not target-specific bug hunt material (that lives under `projects/<name>/`).

## Layout

```
maintainer/
├── README.md       ← you are here
├── agents/         # How Cursor/agents develop the repo and run hunts
├── systems/        # Architecture of what we built (MCP bridge, workspaces, etc.)
├── phases/         # Active plans — what we're doing next
├── shipped/        # Done deliverables (phases fold here when complete)
└── temp/           # Local scratch only (gitignored contents; never shared)
```

## How this relates to the repo

| Area | Purpose |
|------|---------|
| **Repo root** | Shared infra: `core/`, `.cursor/mcp.json`, `scripts/setup/`, verify scripts |
| **`maintainer/`** | Meta: systems, roadmap, agent playbooks, shipped **patterns** — no private hunt trees |
| **`projects/<target>/`** | Per-app hunting: scope, scripts, tools, reports |

Each project owns its own `docs/`, `scripts/`, `tools/`, `reports/`. Start from `projects/_template/`. Inventory of active hunts stays in `projects/README.md` only.

## Lifecycle

1. **Hunt plan** — `projects/<target>/docs/roadmap.md` (ranked next work).
2. **Repo-wide plan** (optional) — draft in `maintainer/temp/` (local), then `maintainer/phases/` → `shipped/`.
3. **Build** in repo root or `projects/<name>/`.
4. **Ship** findings in `projects/<name>/reports/`; fold completed **infra** phases into `maintainer/shipped/` (not per-target shipped docs).
5. **Agents** read `maintainer/agents/` before extending the repo or running hunts.
6. **Share** — `./scripts/share.sh` (excludes hunts + `maintainer/temp/`).

## Quick links

- [Systems overview](./systems/README.md)
- [Agent index](./agents/README.md)
- [Active phases](./phases/README.md)
- [Shipped work](./shipped/README.md)
