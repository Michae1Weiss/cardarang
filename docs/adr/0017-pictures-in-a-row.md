# 0017 Pictures stand in a row when the owner puts them beside each other

- Status: accepted
- Date: 2026-12-12
- Deciders: the owner (option C, rows you make, from three mockups), Claude

## Context

A side showed every picture under the one before it, so two or more could not share a line. The
owner wants pictures side by side. Every front end must draw the same row, a device on an older
version must not break, and the one-text editor of ADR 0016 keeps working with the system's own
selection, drag and undo.

## Options

1. **Pictures flow like words**: neighbours share a line as far as they fit. Nothing new to store,
   but cards already made change: small pictures stacked now would move beside each other.
2. **One height, full width**, as in Photos: a row fills the side's width at one height. Neat,
   but the pictures in a row lose the widths given to them (ADR 0014).
3. **Rows the owner makes**: a picture dropped beside another joins its row, Return between two
   splits it, Backspace at the start of a row joins it to the row above. Each keeps its own size;
   a row too wide wraps as words do. A new flag per picture, stored as places are.

## Decision

Option 3.

- A picture can stand **beside** the picture before it: two columns on `cards` (schema 6),
  `front_beside` and `back_beside`, JSON lists of media ids; they travel in `CardRow` and count in
  its last-writer-wins key. A picture with text between it and the one before stands under it,
  whatever the list says, and so does the first picture of a side.
- `Part::Picture` carries `beside`; `Side::parts` sets it only where the picture before is the
  part right before, and `Side::from_parts` stores it only there. `Side::move_picture`, unused
  since ADR 0016, is gone rather than taught rows.
- A row is drawn as in the side's text view: each picture at the size it has alone, 8 points
  apart, their feet on one line; what does not fit goes on to a new line 12 points lower, as far
  apart as two rows.
- In the editor a row is a line of attachment characters with no text: pictures may share a line
  with each other, never with text. Putting a picture right next to a picture puts it in that
  row; deleting the line break between two rows of pictures joins them.

## Consequences

- A device on an older version shows the pictures of a row under each other, and a card it saves
  syncs to the others without its rows.
- The GTK app does not draw pictures yet; when it does, it draws rows from `Part::Picture`.
- TextKit leaves kerning out between attachments, so the space after a picture in a row is part
  of the attachment's own bounds; its frame and handles are measured from the line's foot, which
  a taller picture beside it makes higher.
