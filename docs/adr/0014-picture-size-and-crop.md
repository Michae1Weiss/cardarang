# 0014 A picture's width belongs to the card; a crop is a new file

- Status: accepted
- Date: 2026-12-06
- Deciders: the owner (option A of the mockups: handles and a bar on the card), Claude

## Context

A picture shows at its own size, at most as wide as the side and 240 points high. The owner
wants to make one smaller or larger and to cut away what does not belong to the card, the way
Pages and Freeform do. Files are immutable ([ADR 0007](0007-content-model.md)), and every front
end must show a card the same way on every device.

## Options

1. **Size**: shrink the file (lossy, cannot grow back) or **store a width with the card** (any
   size any time, the file untouched).
2. **Crop**: store a crop rectangle with the card (every front end must cut) or **keep the part
   as a new file** (front ends only show files; the old file stays until a clean-up).
3. **Interaction**: handles and a bar on the card, an edit sheet as in Photos, or a context menu.

## Decision

- Each side has `widths` beside `media`: media id to points, stored as the JSON columns
  `front_widths` and `back_widths` of `cards` (schema 4), so a width wins or loses a sync merge
  with the rest of the card. Widths of media no longer on the side are dropped on save; a width
  is 40 to 2000 points (`PICTURE_WIDTHS`). A picture without a width shows at its own size.
- A shown width is capped at the side's width, so Large (2000) means as wide as the side on any
  screen. Small and Medium are 120 and 240 points on the picture's longest side.
- Cropping writes the part kept as a new medium (PNG stays PNG, anything else JPEG), replaces the
  old id on the side, and gives the new one the width that keeps the part at the scale it had.
- On the card (option A of the mockups): a tap selects a picture; its corners drag its width; a
  bar under it offers Crop, S, M, L, Original Size and Remove. Animated pictures have no Crop.

## Consequences

- Front ends that ignore `widths` show pictures at their own size, as before.
- Each crop leaves the old file on disk until a clean-up exists.
- The GTK app keeps widths when it edits a card's text, but does not draw them yet.
