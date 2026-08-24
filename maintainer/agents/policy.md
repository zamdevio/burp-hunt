# Policy

Machine-enforced rules of engagement for hunts and Burp MCP.

## Files

| Path | Role |
|------|------|
| `projects/<target>/config/policy.yml` | **Enforced** |
| `projects/<target>/docs/scope.md` | Human RoE |
| `core/lib/policy.py` | Shared loader |
| `core/bridge.py` | MCP gate |
| `maintainer/systems/core/policy.md` | Schema |

## Before MCP traffic

1. `projects/<target>/config/policy.yml` exists
2. Open / cwd under `projects/<target>/` (or set `BURP_POLICY_PATH`)
3. Reload MCP after env changes

## Destructive unlock

```bash
export BURP_ALLOW_DESTRUCTIVE=1   # authorized only
```

## Script parity

```bash
python3 core/lib/policy_cli.py check-host HOST --project-root projects/<target>
./scripts/policy_test.sh
```

See also [burpmcp.md](./burpmcp.md), [bughunt.md](./bughunt.md).
