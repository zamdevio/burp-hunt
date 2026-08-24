# Phases

**Repo-wide** multi-step plans only (infra, layout migrations, setup/share tooling).

Per-target hunt plans live in each project’s own roadmap:

```text
projects/<target>/docs/roadmap.md
```

Completed **repo** deliverables: [../shipped/](../shipped/).

Scratch drafts: [../temp/](../temp/) (local only; never share).

## When to use this folder

- Cross-project or core changes (e.g. logging policy, setup scripts, `share.sh`)
- Draft in `maintainer/temp/`, then promote here or to `shipped/` when done

Do **not** put target-specific next tests here — use that project’s `docs/roadmap.md`.

## Phase doc template (repo-wide work)

- **Goal** — one sentence
- **Scope** — in/out
- **Tasks** — checklist
- **Exit criteria** — done when…
- **Links** — scripts, system docs, commits (not private hunt paths)
