# 0005 One home per kind of information

- Status: accepted
- Date: 2026-11-29
- Deciders: the owner, Claude

## Context

Taken from the owner's wot-blitz project (its ADR 0007): there, open work had spread over more
than ten places (journal "Next" lists, plan files, "Open" sections of topic pages), about 250
items, many listed two to five times and about 90 already done, with some 35 contradictions
between pages. Cardarang is small and can start with the structure instead of migrating to it.

## Options

1. Notes wherever they are written (README, TODO files, doc sections).
2. One home per kind of information, with work in GitHub issues.
3. The same, with work in a backlog file in the repository.

## Decision

Option 2, scaled down:

| Kind | Home |
|---|---|
| What the app should be, for whom, and its use cases | [PRODUCT.md](../../PRODUCT.md) |
| Why the code is built this way | `docs/adr/` |
| Terms | [docs/glossary.md](../glossary.md) |
| Work: bugs, tasks, decisions waiting on the owner | GitHub issues, once the repository is on GitHub |
| What happened | git history: commit messages say what changed and why |
| How to work in the repository | [AGENTS.md](../../AGENTS.md) |

- Docs state the present: no "TODO", "Next" or dated status paragraphs in them; open work is an
  issue, history is git.
- PRODUCT.md is the owner's document: an AI assistant proposes changes to it and marks what it
  added, it does not rewrite the owner's words.
- Unlike wot-blitz, no journal and no feature registry: one person and one small codebase do not
  need them yet. Add them when git history stops being enough.

## Consequences

- Until the repository is on GitHub, open work lives in PRODUCT.md "Open questions" and in
  conversation; that is the gap this record leaves open.
- A new kind of information gets a row here before it gets a file.
