# Project policy

**Status:** Shipped — [../shipped/core/policy.md](../shipped/core/policy.md)  
**Agent playbook:** [../../agents/policy.md](../../agents/policy.md)

Machine-readable rules of engagement per target.

## Layout

```
projects/<target>/config/policy.yml   ← enforced
projects/<target>/docs/scope.md       ← human narrative
core/lib/policy.py                  ← loader
core/bridge.py                      ← MCP gate
```

## Script CLI

```bash
python3 core/lib/policy_cli.py check-host HOST --project-root projects/<target>
./scripts/policy_test.sh
```

See full schema in prior sections — unchanged from v1.

## Audit

JSONL under `projects/<target>/logs/burp-mcp/` (gitignored).
