# Systems

Canonical descriptions of **repo-level systems**.

## Core

| Doc | System |
|-----|--------|
| [layout.md](./core/layout.md) | Root vs `maintainer/` vs `projects/` vs `core/` |
| [bridge.md](./core/bridge.md) | Cursor ↔ stdio ↔ Python bridge ↔ Burp SSE |
| [policy.md](./core/policy.md) | Project `config/policy.yml` + bridge enforcement |

## Projects

| Doc | System |
|-----|--------|
| [workspace.md](./projects/workspace.md) | Per-target hunt workspace pattern |
| [logging.md](./projects/logging.md) | `logs/<RUN_ID>/` + `reports/` |
| [storage.md](./projects/storage.md) | Retired — points to logging |

When a system changes, update the doc here **and** [../shipped/](../shipped/).
