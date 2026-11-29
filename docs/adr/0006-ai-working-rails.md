# 0006 How AI assistants work here

- Status: accepted
- Date: 2026-11-29
- Deciders: the owner, Claude

## Context

Most of Cardarang is written by Claude Code. The owner's wot-blitz project measured how that
costs and fails (its ADR 0014, from the transcripts of one session):

- Rereading a growing context on every call is what costs (45–65 % of an agent's cost), not the
  shared context between agents; one loop that resets between tasks was about 21 % cheaper than
  five agents, one that never resets about as expensive or worse.
- Waits over 5 minutes expire the prompt cache, and the whole context is written again.
- Agents reported visual features as done that were wrong on screen, because every test was
  headless.

Cardarang's risks are the same kind: an app whose value is how it looks and feels.

## Decision

1. **Work in the main loop.** An agent only for an independent task with named files and its
   own check, or output too long for the main context; say why when starting one.
2. **One task per context.** At a task's end: tests, the docs it changed, a commit if the owner
   asked for one; then a fresh session or `/clear` before unrelated work.
3. **Seen on screen.** Passing tests prove the logic, not the picture. A visual change is done
   only after a screenshot of the running app (the `CARDARANG_*` hooks, AGENTS.md); feel
   (gestures, animation) stays open until the owner has tried it. Every report says how it was
   checked.
4. **Commits only when the owner asks.**
5. **On GitHub as the bot.** Once the repository is on GitHub, AI assistants act through
   `gh-bot` (the owner's GitHub App `michae1weiss-agent`): `gh-bot <gh args>` for issues and
   pull requests, `gh-bot commit` and `gh-bot push` for commits, never the owner's account.
   What the bot writes carries no "Generated with Claude Code" footer: the bot's name says it.

## Consequences

- Less parallel speed; tasks take longer on the clock.
- `gh-bot` needs the app installed on the repository first (GitHub settings, Applications,
  `michae1weiss-agent`, Configure).
