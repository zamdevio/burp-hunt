# Projects workspace

Each subdirectory of `projects/` is an independent **black-box security testing workspace** for one deployed application.

## Default skeleton (flexible)

```
projects/<target>/
├── README.md           # Targets, quick start, status
├── config/
│   ├── env.example
│   ├── policy.yml      # machine-enforced RoE (see ../core/policy.md)
│   └── secrets.env     # gitignored
├── docs/               # scope, roadmap, OpenAPI snapshot, routes index
├── scripts/            # login, smoke, checklist, lib/
├── tools/              # Python probes, shared client lib
├── logs/               # Script runs — see logging.md
├── reports/            # Dated markdown findings (committed)
└── sessions/           # gitignored auth cookies
```

Copy from `projects/_template/` for a new hunt. Leading `_` marks meta skeletons (not engagements).

Portable share (no private hunts): `./scripts/share.sh`.

## Logging (in-repo)

```
projects/<target>/logs/YYYY-MM-DDTHHMMSSZ/   # local only (gitignored)
├── manifest.json
├── *.log
└── capture/
```

Full spec: [logging.md](./logging.md).

## Typical script ladder

Layouts differ per target; a common pattern:

| Script | Purpose |
|--------|---------|
| `login.sh` | Get session cookie / token; save under `sessions/` |
| `smoke.sh` | Fast authenticated sanity checks |
| `checklist.sh` | Orchestrate a full pass |
| target-specific | AuthZ matrix, LFI probes, etc. under `scripts/` + `tools/` |

All should support `-h` / `--help`. Shared shell helpers often live in `scripts/lib/common.sh`.

## Active projects

Listed in [`projects/ACTIVE.md`](../../../projects/ACTIVE.md) (local inventory; omitted from `./scripts/share.sh`).
Conventions: [`projects/README.md`](../../../projects/README.md).
