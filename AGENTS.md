# Cardarang

A flashcard app that makes studying as quick as swiping: a Rust core (decks, cards, FSRS,
storage, sync) with a native front end per platform: Linux (GTK 4 + libadwaita) first, then the
web, then macOS and iOS ([ADR 0001](docs/adr/0001-rust-core-native-front-ends.md)). What it
should be and for whom: [PRODUCT.md](PRODUCT.md), the owner's document.

## Where things live

Each kind of information has one home ([ADR 0005](docs/adr/0005-one-home-per-kind-of-information.md)):

| Kind | Home |
|---|---|
| What the app should be, use cases, open product questions | [PRODUCT.md](PRODUCT.md) |
| Why the code is built this way | [docs/adr/](docs/adr/README.md) |
| Terms | [docs/glossary.md](docs/glossary.md) |
| How comments are written | [docs/COMMENTS.md](docs/COMMENTS.md) |
| Work to do | GitHub issues, once the repository is on GitHub |
| What happened | git history |
| Screenshots of apps the owner likes | `docs/inspiration/` |

## Repository map

| Path | What |
|---|---|
| `crates/cardarang-core/` | the core: `collection.rs` (decks, cards, media, answers, study order), `side.rs` (a side's text, pictures, their widths, places, rows and borders), `schema.rs` (tables and migrations), `markdown.rs` (card text), `media.rs` (file formats and storage), `schedule.rs` (FSRS), `sync.rs`, `time.rs` (study day); tests in `tests/` |
| `crates/cardarang-ffi/` | the core's API for Swift through UniFFI (`CardCollection`, records, `parse_markdown`); `tests/api.rs` |
| `crates/uniffi-bindgen/` | the binding generator at the workspace's UniFFI version (`just swift`) |
| `crates/cardarang-linux/` | the GTK app, binary `cardarang`: `home.rs`, `deck_page.rs`, `study.rs` (+ `card_stage.rs`), `add_cards.rs`, `dialogs.rs`, `style.css` |
| `apple/` | the iPhone and Mac apps (SwiftUI, XcodeGen): build steps in `apple/README.md` |

## Build, run, test

`just` lists the recipes; the commands behind them:

```sh
cargo test --workspace                                   # core tests (study rules, sync convergence)
cargo clippy --workspace --all-targets -- -D warnings    # lint
cargo run -p cardarang-core --example seed -- FILE    # a collection with sample decks
CARDARANG_DATA=FILE cargo run -p cardarang-linux   # the app on that collection
```

The app's data lives in `~/.local/share/cardarang/collection.sqlite`; use
`CARDARANG_DATA` for anything experimental.

**Screenshots** without clicking (`crates/cardarang-linux/src/debug.rs`): `CARDARANG_OPEN`
(`study`, `add`, `deck:<name>`), `CARDARANG_REVEAL=1`, `CARDARANG_DRAG=<px>`, and
`CARDARANG_SCREENSHOT=FILE.png` renders the window and quits. Run `cargo build` first:
clippy does not rebuild the binary. `just shot FILE.png` does both.

## Conventions

- The core owns every rule and does no I/O beyond its SQLite file; front ends draw and call it.
  Any schema change keeps `tests/sync.rs` passing: two devices must converge.
- Reviews are never edited in place ([ADR 0002](docs/adr/0002-review-log-is-the-truth.md)).
- Terms as in the glossary; comments per [docs/COMMENTS.md](docs/COMMENTS.md) for code you
  write or touch, no bulk rewrites.
- A decision that shapes the project gets an ADR (`docs/adr/template.md`).
- PRODUCT.md belongs to the owner: propose changes and mark what you add (_(from chat)_), never
  rewrite their words without being asked.

## How AI assistants work here

[ADR 0006](docs/adr/0006-ai-working-rails.md):

- Work in the main loop; an agent only for an independent task with its own check, and say why.
- One task per context; finish it (tests, docs, a commit if asked), then a fresh session.
- Tests prove logic, not looks: a visual change is done only after a screenshot of the running
  app; gestures and animation stay open until the owner has tried them. Say how it was checked.

## Guardrails

- **English only** in the repository and in git.
- **Commit only when the owner asks.** Run `git status --short` before every commit.
- **On GitHub as the bot**: once the repository is on GitHub, act through `gh-bot` (the owner's
  GitHub App `michae1weiss-agent[bot]`, `~/.local/bin/gh-bot`): `gh-bot <gh args>` for issues and
  pull requests, `gh-bot commit` and `gh-bot push` for commits, never the owner's account. What
  the bot writes never speaks as the owner and carries no "Generated with Claude Code" footer.
- No personal data (names, e-mail addresses, home paths) in the repository.
