# Agents

Playbooks for Cursor agents (and humans) in this Burp workspace.

```
maintainer/agents/
├── README.md     ← you are here
├── bughunt.md    ← black-box testing on projects/<target>/
├── develop.md    ← grow the repo, add projects, keep the tree clean
├── burpmcp.md    ← Burp MCP tools and verify steps
├── policy.md     ← project policy.yml and bridge enforcement
└── git.md        ← when to commit / what never to commit
```

Cold start: also loaded via `.cursor/rules/` (especially `workspace.mdc`, `logging.mdc`).

## Modes

| Mode | Goal | Read |
|------|------|------|
| Hunt | Find issues on a deployed target | [bughunt.md](./bughunt.md) + `projects/<target>/` |
| Develop | Scaffold, scripts, bridge, layout | [develop.md](./develop.md) |
| Traffic | Send/inspect HTTP via Burp MCP | [burpmcp.md](./burpmcp.md) + [policy.md](./policy.md) |
| Persist | Recoverable history without leaking secrets | [git.md](./git.md) |

## Thumb rules

1. Black-box by default — HTTP/OpenAPI unless scope says otherwise.
2. All hunt artifacts under `projects/<target>/` — keep the repo root thin.
3. Script runs → `logs/<RUN_ID>/` (local; gitignored). Never commit `sessions/` or `codebase/`.
4. Reports + scripts + docs (+ `docs/roadmap.md`) are durable — follow [git.md](./git.md). Logs stay local.
5. When the tree gets messy, clean it up (see [develop.md](./develop.md)).
