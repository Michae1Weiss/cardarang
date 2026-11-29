# 0007 Content model: Markdown text, attached media, drafts, reviews by slot

- Status: accepted
- Date: 2026-11-29
- Deciders: the owner (Markdown, uncover, media now), Claude

## Context

Cards hold plain text. The owner needs images, formatted text, audio and animations ("without
media the app is as good as useless, visual learning is very important"), cards captured with
only a front (drafts), and going back to a card to keep or change its grade
([PRODUCT.md](../../PRODUCT.md) "Use cases"). All of it syncs between devices
([ADR 0003](0003-offline-first-sync.md)), and an AI edits cards through MCP
([ADR 0008](0008-mcp-server.md)). Changing the schema after release means migrating every
device, so the model is settled before more screens are built.

## Options

1. **Text**: HTML (what Anki stores; any editor, hard to edit by hand or by AI, unsafe to render)
   or **Markdown** (readable as typed, easy for an AI, one parser in the core for every platform).
2. **Media position**: inline in the text (`![](media:…)`; flexible layout, but every editor must
   be a rich editor that hides long references) or **attached to a side** (an ordered list per
   side; plain text editors stay plain, the layout is the front end's).
3. **Media storage**: blobs in SQLite (one file, but large WAL writes and slow sync) or **files
   addressed by their SHA-256** next to the collection (immutable, deduplicated, synced apart).
4. **Undo and grade changes**: delete reviews (cannot sync) or **append a newer version of a
   review** (merges as a set like every other review).

## Decision

**Text.** `front` and `back` are Markdown. The core parses them (pulldown-cmark) into one
`RichText` tree that every front end renders, so formatting looks the same everywhere:
paragraphs, line breaks, bulleted and numbered lists, **bold**, *italic*, underline as
`<u>…</u>` (the only HTML accepted; any other HTML stays literal text), ~~strikethrough~~,
inline code and code blocks. Anything else (headings, tables, links) renders as its text.

**Media.** Each side has an ordered list of media, stored with the card row (`front_media`,
`back_media`, JSON arrays of hashes), so a card and its media win or lose a sync merge together.

- A medium is a file in `media/` next to the collection, named by the SHA-256 of its bytes, and
  a row in `media` (hash, kind, MIME type, size, width and height for images and video).
- Accepted formats, recognised by their bytes, not their name: PNG, JPEG, GIF, WebP (still or
  animated); MP3, AAC/M4A; MP4. Front ends convert anything else on import (an iPhone photo
  from HEIC to JPEG). At most 25 MB per file.
- Files are immutable: an edit adds a new file. Unreferenced files are removed only by an
  explicit clean-up, never during a sync.
- Sync transfers rows as before and files apart: the client asks which hashes the other side
  lacks, then uploads or downloads only those.

**Drafts.** A card whose back has no text and no media is a draft: listed in its deck, never
studied. A front needs text or media (a picture alone is a valid question).

**Reviews by slot.** Every review belongs to a slot, the id of the first answer it stands for. A
newer row in the same slot replaces it: with a grade it changes the grade (keeping the slot's
original time), without a grade (`answer` NULL) it undoes the answer. The newest row of a slot
(by `created_ms`, then id) counts; replay uses the counting rows that have a grade. Reviews stay
append-only, so undo and grade changes sync like any answer, also after a sync.

**Migrations.** The schema carries its version in `PRAGMA user_version`; opening a collection
migrates it in one transaction, oldest step first.

## Consequences

- Text fields stay readable in the database, in MCP results and in exports.
- A picture always sits above or below the text, never in the middle of a sentence.
- Media of deleted cards stay on disk until a clean-up exists.
- Undo works on synced answers too, on every device.
