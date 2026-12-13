# Architecture decision records

One file per decision that shapes the project, in a short
[MADR](https://adr.github.io/madr/) form: context, the options considered, the decision and its
consequences. Numbered in order. A record is not edited once accepted: a later decision gets a
new record, and the old one's status becomes "superseded by NNNN".

New record: copy [template.md](template.md), take the next number, add a row below.

| # | Decision | Status |
|---|---|---|
| [0001](0001-rust-core-native-front-ends.md) | A Rust core shared by a native front end per platform | accepted |
| [0002](0002-review-log-is-the-truth.md) | The review log is the source of truth; schedules are a cache | accepted |
| [0003](0003-offline-first-sync.md) | Offline-first sync: full copy per device, last-writer-wins, reviews as a set | accepted |
| [0004](0004-binary-grading.md) | Two grades with FSRS: knew it or not | accepted |
| [0005](0005-one-home-per-kind-of-information.md) | One home per kind of information | accepted |
| [0006](0006-ai-working-rails.md) | How AI assistants work here | accepted |
| [0007](0007-content-model.md) | Content model: Markdown text, attached media, drafts, reviews by slot | accepted |
| [0008](0008-mcp-server.md) | MCP: one tool layer over the core, local over stdio first, remote with OAuth later | accepted |
| [0009](0009-apple-apps.md) | Apple apps: SwiftUI over the core through UniFFI, iPhone first | accepted; "Data" superseded by 0010 |
| [0010](0010-apple-collection-in-app-group.md) | On Apple devices the collection lives in an App Group container | accepted |
| [0011](0011-a-session-ends.md) | A session ends: a forgotten card returns once, then waits at least ten minutes | accepted |
| [0012](0012-mac-app-from-the-same-views.md) | The Mac app: a second target of the same SwiftUI code, laid out as a Mac app | accepted |
| [0013](0013-deck-colour-and-symbol.md) | A deck has a colour and a symbol, stored by name and synced like its name | accepted |
| [0014](0014-picture-size-and-crop.md) | A picture's width belongs to the card; a crop is a new file | accepted |
| [0015](0015-pictures-between-paragraphs.md) | A picture has a place among the side's paragraphs | accepted; editing as blocks superseded by 0016 |
| [0016](0016-a-side-is-edited-as-one-text.md) | A side is edited as one text, its pictures on lines of their own | accepted; one picture a line amended by 0017 |
| [0017](0017-pictures-in-a-row.md) | Pictures stand in a row when the owner puts them beside each other | accepted |
| [0018](0018-picture-borders.md) | A picture can have a border: a shadow, an outline or a frame | accepted |
