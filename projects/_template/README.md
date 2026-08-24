# `_template` — new hunt skeleton

Copy this folder when starting a target:

```bash
cp -a projects/_template projects/<target>
# then edit README, config/policy.yml, config/env.example, docs/*
```

Do **not** hunt from `_template` itself — it is a meta skeleton (safe to share).

## Checklist

1. Rename mental model: `<target>` = hostname or short eng name
2. Fill `config/policy.yml` hosts allow-list
3. Copy `config/env.example` → `config/secrets.env` (gitignored)
4. Write `docs/scope.md` + `docs/roadmap.md`
5. Open `projects/<target>/` in Cursor so MCP loads this policy
6. Add a row to [`../README.md`](../README.md)

See [`../README.md`](../README.md) for the full layout.
