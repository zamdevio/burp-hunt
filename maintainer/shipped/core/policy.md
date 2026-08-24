# Shipped: Project policy enforcement

**Shipped:** 2026-07-21  
**System doc:** [../../systems/core/policy.md](../../systems/core/policy.md)

## What

Per-target `config/policy.yml` enforced by the Burp MCP bridge and shared with project scripts.

## Why

Prompt rules are guidance; the bridge is the security boundary for multi-project hunts.

## Components

| Path | Purpose |
|------|---------|
| `core/lib/policy.py` | Policy engine |
| `core/lib/policy_cli.py` | Shell/script CLI |
| `core/bridge.py` | MCP gate + audit |
| `projects/<target>/config/policy.yml` | Per-target contract |
| `maintainer/agents/policy.md` | Agent playbook |

## Verify

```bash
./scripts/policy_test.sh
python3 core/lib/policy_cli.py check-host HOST --project-root projects/<target>
```

## Commits

- `02811a2` — feat(core): project policy enforcement, bridge gate
