# 0016 A side is edited as one text, its pictures on lines of their own

- Status: accepted; pictures sharing a line amended by 0017
- Date: 2026-12-08
- Deciders: the owner (one field per side as in Notes), Claude

## Context

ADR 0015 gave each picture a place among the side's paragraphs, and the iPhone and Mac apps
edited a side as blocks: a text field per gap between pictures, empty ones showing "Text", and a
picture moved with Move Up and Move Down or Option-arrow. The owner wants one field per side as in
Notes: type before, between and after pictures, drag a picture through the text, cut and paste it
like text. The storage of ADR 0015 stays: text, media list, places and widths.

## Options

1. **Keep the blocks** and hide their seams: fields that look like one, focus moving between them
   on the arrow keys. Selection, drag and paste still stop at every picture.
2. **One text view per side with the pictures as attachments** (TextKit 2, `NSTextAttachment` in
   `UITextView` and `NSTextView`): the system's own selection, undo, drag and paste across the
   whole side; the app converts the text to and from the stored parts.
3. **A web view with a rich text editor**: one editor for every platform, but not native, slower
   to start in a list of cards, and a bridge between JavaScript and the core.

## Decision

Option 2.

- While a side is edited, it is one text: its Markdown as typed, raw, and each medium as one
  attachment character on a line without text (pictures on one line are a row, ADR 0017). A
  picture never shares a line with text; typing next to one breaks the line. Outside editing the side shows as rendered Markdown with the pictures
  in place, as before.
- The text converts to a `SideDraft` (texts between pictures, the pictures with their widths) and
  back; the core's `side_from_parts` and `side_parts` store and load it as in ADR 0015. The line
  breaks around a picture are not stored.
- A side holds a medium once: pasting or dropping a picture the side already has elsewhere leaves
  it out. A piece of a side on the clipboard or in a drag is a `Clip` (text and media ids with
  widths, the type `my.w84.cardarang.side-piece`, inside the app only) with its plain text for
  other apps.
- A drag within the same side moves through the app's own code, not the text view's: on iPhone
  the fast same-view drop puts the text in as a string and loses the pictures, and on both
  platforms the text view inserts before it deletes, so the side briefly holds the picture twice.
  The move is one undo.
- The picture tools of ADR 0014 stay: a tap or click selects a picture, the bar under it offers
  Crop, S, M, L, Original Size and Remove, corners drag its width. Move Up and Move Down, and
  their Option-arrow keys, are gone: a picture moves by dragging, or by cut and paste.
- A side keeps its layout when it is edited: text and pictures stand as far apart, and lines of
  text as high, as in the rendered side, and selecting a picture moves nothing. Its bar floats
  over the text under the picture, or over the picture's foot where the side ends there, and
  hides while something is dragged.
- An animated GIF or WebP is still while edited; it moves again when the side is shown.

## Consequences

- One `UITextView` or `NSTextView` per side (`SideTextView.swift`, conversion in `SideText.swift`)
  replaces the field per gap; deck page focus, Return on the front and Escape work as before.
- The core's `move_picture` is no longer used by the Apple apps.
- On iPhone the text view keeps first responder while a drag is under way, or the keyboard would
  close and the side stop being editable before the drop.
- Formatting stays Markdown typed or put around the selection by the format bar; the text view
  shows the marks, not their effect, while editing.
