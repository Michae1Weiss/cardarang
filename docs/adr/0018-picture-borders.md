# 0018 A picture can have a border: a shadow, an outline or a frame

- Status: accepted
- Date: 2026-12-12
- Deciders: the owner (all three styles, picked from one button's menu, from mockups), Claude

## Context

Every picture on a side was drawn the same way, its corners rounded. The owner wants a picture
to stand out from the page in one of a few ways, chosen per picture. As with widths (ADR 0014)
and rows (ADR 0017), the choice belongs to the card, must reach every device, and the side's
editor (ADR 0016) must draw it exactly as the rendered side does.

## Options

1. **One style for all pictures**, a setting of the app: nothing to store per card, but a card
   cannot mix a photo with a shadow and a diagram with an outline.
2. **A border per picture per side**, stored as widths are: a few named styles, picked under the
   selected picture.
3. **Free styling** (colour, thickness, radius): more to store, sync and draw alike, and more to
   choose for a flashcard.

## Decision

Option 2, with three styles, picked from one button in the bar under a selected picture that
opens a menu: None, Shadow, Outline, Frame.

- **Shadow**: a soft shadow below the picture. **Outline**: a hairline round the picture's edge,
  grey enough to show on a light and a dark page. **Frame**: a white mat around the picture,
  as a printed photo, with a faint shadow; the picture's corners nearly square.
- Stored per side as a JSON object of media id to the style's name, in two columns on `cards`
  (schema 7), `front_borders` and `back_borders`. They travel in `CardRow` by name and count in
  its last-writer-wins key. A name this version does not know reads as no border, and the row
  syncs on with it unchanged.
- `Side::borders`, and `Part::Picture` carries `border`, as it carries `width`.
- The room a shadow or frame takes around the picture is part of its size on the side: the
  picture's width is its own, the room comes on top, and a picture as wide as the side is
  narrower by its room. Rows space and wrap the pictures with their room.
- On Apple devices the rendered side and the editor draw a border from the same images, made by
  one drawing function (`BorderArt`), so edit mode stays the same to the pixel.
- A new border in the editor is a new attachment in the picture's place, one step to undo, as a
  new width or a crop is.

## Consequences

- A device on an older version draws bordered pictures without their border; a card it saves
  syncs to the others without the borders.
- A new style later is a new name; older versions keep it as no border.
- The GTK app does not draw pictures yet; when it does, it draws borders from `Part::Picture`.
