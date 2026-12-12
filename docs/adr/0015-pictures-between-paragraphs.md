# 0015 A picture has a place among the side's paragraphs

- Status: accepted; editing a side as blocks superseded by 0016
- Date: 2026-12-07
- Deciders: the owner (blocks, option II, over pictures inside the text; the build left to
  Claude), Claude

## Context

A side was its text followed by its pictures. The owner wants to put text between two pictures
and to move a picture above another or into the text, as one can in Notes or Notion. Every
front end (iPhone, Mac, Linux, web) must show a side the same way, devices on an older version
must not break, and the text stays Markdown that search and the Linux entries use as it is.

## Options

1. **Pictures inside the text**, as references in the Markdown (`![](media:…)`): one field as in
   Notes, but each platform needs a rich text editor that shows pictures inside text, and the
   text the Linux app and search see fills with references.
2. **A side as a list of blocks** in a new column, text and pictures in turn: what block editors
   store, but the text and media columns would be replaced, and a device on an older version
   would see an empty side.
3. **A place per picture**: the text and the media list stay; each picture gets the number of
   the text's paragraphs before it. Front ends show and edit the side as blocks built from it
   (the Apple apps edit it as one text since ADR 0016).

## Decision

Option 3.

- A paragraph is a run of lines that are not blank. A picture's place is how many paragraphs come
  before it; a picture without one, or with a place past the end, comes after the text, as before.
  Pictures keep the order of the media list, and a place smaller than the one before it counts
  as that one.
- Two columns on `cards` (schema 5): `front_places` and `back_places`, JSON objects of media id
  to place, as the widths; they travel in `CardRow` and count in its last-writer-wins key.
- The core turns a side into parts (`Side::parts`: text, picture, text, …), cutting the text only
  where a picture goes, so Markdown that spans a blank line stays whole unless a picture is put
  there; and builds a side from parts (`Side::from_parts`), joining the texts with a blank line.
  Moving a picture one step (`Side::move_picture`) passes one paragraph or one picture; removed
  with ADR 0017, as nothing used it after ADR 0016.

## Consequences

- A device on an older version shows every picture after the text and, if it saves the card,
  keeps the places, as it keeps the widths.
- The GTK app shows pictures after the text until it draws parts too.
- Text typed between two pictures is a paragraph like any other: search finds it, and the Linux
  entries show it in the text.
