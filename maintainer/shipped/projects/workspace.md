# Shipped: Projects workspace

**Shipped:** 2026-07-15  
**System doc:** [../../systems/projects/workspace.md](../../systems/projects/workspace.md)

## What

The **`projects/`** pattern for per-target black-box security testing — separate from repo core infra. New hunts start from `projects/_template/`.

## Why

One repo, many hunt targets; repeatable layout; credentials and captures out of git. Portable shares omit private hunts via `./scripts/share.sh`.

## Components

| Path | Purpose |
|------|---------|
| `projects/README.md` | Conventions + how to add a target |
| `projects/_template/` | Safe skeleton (copy → `projects/<target>/`) |
| `projects/<target>/` | Hunt directory (docs, scripts, tools, logs, reports) |
| In-repo `logs/<RUN_ID>/` | Script evidence (see logging system doc) |

## Verify

```bash
ls projects/_template
cat projects/README.md
./scripts/share.sh --dry-run
```

## Commits

- `5384d11` — docs: add projects workspace layout for security testing
