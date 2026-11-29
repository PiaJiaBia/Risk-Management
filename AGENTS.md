## Agent skills

### Issue tracker

Track issues and specs in GitHub Issues for PiaJiaBia/Risk-Management. Read `docs/agents/issue-tracker.md` before issue operations.

### Triage labels

Use the five default triage labels. Read `docs/agents/triage-labels.md` when classifying issues.

### Domain docs

Use a single-context layout: root `GLOSSARY.md` and `docs/adr/`. Read `docs/agents/domain.md` before exploring the codebase.

### Architecture memory

Before adding application code or changing module boundaries, read `docs/adr/0005-layer-first-architecture.md` and section 10 of `docs/architecture.md`. GitHub #8 records the architecture baseline only; it is not an implementation ticket. Create directories when actual code needs them. Current work implements the browser UI for #1 in `web/`; backend capabilities remain separate work.
