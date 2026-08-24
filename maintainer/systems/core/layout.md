# Repo layout

Three layers — don't mix concerns.

```
BurpSuite/
├── .cursor/mcp.json          # ${workspaceFolder}/core/mcp.sh
├── core/                     # Shared runtime (bridge, policy, mcp entry)
│   ├── bridge.py
│   ├── mcp.sh
│   └── lib/
├── config/local.env.example  # Optional overrides (local.env gitignored)
├── requirements.txt
├── scripts/
│   ├── setup/                # env, python, mcp registration, burp, wsl, platforms
│   │   ├── lib.sh            # core helpers (sources wsl/*.sh)
│   │   ├── wsl/              # WSL net + firewall (NAT / mirrored)
│   │   │   ├── net.sh
│   │   │   ├── firewall.sh
│   │   │   ├── mcp-firewall.sh
│   │   │   └── mcp-firewall.ps1
│   │   ├── platforms/
│   │   │   ├── windows/      # Burp launchers + loader
│   │   │   ├── unix/
│   │   │   └── staging/burp/
│   │   └── burp/             # Burp home orchestrator
│   ├── check.sh, test.sh
│   └── policy_test.sh
├── maintainer/               # Meta: systems, agents, shipped
└── projects/<target>/        # Per-target hunts
```

## What goes where

| Question | Location |
|----------|----------|
| MCP bridge? | [bridge.md](./bridge.md) |
| Project policy? | [policy.md](./policy.md) |
| Hunt workspace pattern? | [../projects/workspace.md](../projects/workspace.md) |
| Run logs? | [../projects/logging.md](../projects/logging.md) |
| Agent behavior? | `maintainer/agents/` |
| Shipped history? | `maintainer/shipped/` |

## Gitignore highlights

- `.venv/`, `config/local.env`
- `projects/**/sessions/`, `projects/**/logs/**` (except `logs/README.md`), `projects/**/codebase/`
- `maintainer/temp/*` (except README)

See [../projects/logging.md](../projects/logging.md).
