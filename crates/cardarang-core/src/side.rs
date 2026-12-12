//! One side of a card: Markdown text, its pictures in order, and for each picture an optional
//! width and place, and whether it stands beside the picture before it. Front ends show and edit
//! a side as parts, text and pictures in turn, built here so that every one of them puts a
//! picture in the same spot.
//! Rules: docs/adr/0015-pictures-between-paragraphs.md, docs/adr/0017-pictures-in-a-row.md

use std::collections::{BTreeMap, BTreeSet};

use crate::media::MediaId;

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Side {
    pub text: String,
    pub media: Vec<MediaId>,
    /// Pictures given a width, in points; the others show at their own size. Entries for media
    /// not on the side are dropped on save.
    pub widths: BTreeMap<MediaId, u32>,
    /// How many paragraphs of `text` come before a picture; a picture without one comes after
    /// the text. Entries for media not on the side are dropped on save.
    pub places: BTreeMap<MediaId, u32>,
    /// Pictures in a row with the picture before them rather than under it; one with text
    /// between it and that picture stands under it all the same. Entries for media not on the
    /// side are dropped on save.
    pub beside: BTreeSet<MediaId>,
}

/// The narrowest and widest a picture can be made, in points.
pub const PICTURE_WIDTHS: std::ops::RangeInclusive<u32> = 40..=2000;

/// A piece of a side as it is shown: trimmed text that is never empty, or a picture, `beside`
/// when it stands in a row with the picture right before it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Part {
    Text(String),
    Picture { id: MediaId, width: Option<u32>, beside: bool },
}

impl Side {
    pub fn text(text: impl Into<String>) -> Self {
        Side { text: text.into(), ..Side::default() }
    }

    pub fn with_media(text: impl Into<String>, media: Vec<MediaId>) -> Self {
        Side { text: text.into(), media, ..Side::default() }
    }

    pub fn is_empty(&self) -> bool {
        self.text.trim().is_empty() && self.media.is_empty()
    }

    /// The side in the order it is shown. The text is cut only where a picture goes, so
    /// Markdown spanning a blank line stays whole elsewhere.
    pub fn parts(&self) -> Vec<Part> {
        let ends = paragraph_ends(&self.text);
        let mut parts = Vec::new();
        let (mut from, mut done) = (0, 0);
        for (id, place) in self.media.iter().zip(self.effective_places(ends.len())) {
            if place > done {
                push_text(&mut parts, &self.text[from..ends[place - 1]]);
                (from, done) = (ends[place - 1], place);
            }
            let beside = self.beside.contains(id) && matches!(parts.last(), Some(Part::Picture { .. }));
            parts.push(Part::Picture { id: id.clone(), width: self.widths.get(id).copied(), beside });
        }
        push_text(&mut parts, &self.text[from..]);
        parts
    }

    /// The side made of `parts`, the texts joined by a blank line. Pictures after all the text
    /// get no place, so text added at the end later, as the Linux entries do, stays above them.
    pub fn from_parts(parts: &[Part]) -> Self {
        let mut side = Side::default();
        let (mut paragraphs, mut after_picture) = (0, false);
        for part in parts {
            match part {
                Part::Text(text) => {
                    let text = text.trim();
                    if text.is_empty() {
                        continue;
                    }
                    after_picture = false;
                    if !side.text.is_empty() {
                        side.text.push_str("\n\n");
                    }
                    side.text.push_str(text);
                    paragraphs += paragraph_ends(text).len();
                }
                Part::Picture { id, width, beside } => {
                    side.media.push(id.clone());
                    side.places.insert(id.clone(), paragraphs as u32);
                    if let Some(width) = width {
                        side.widths.insert(id.clone(), *width);
                    }
                    if *beside && after_picture {
                        side.beside.insert(id.clone());
                    }
                    after_picture = true;
                }
            }
        }
        side.places.retain(|_, place| *place as usize != paragraphs);
        side
    }

    /// Each picture's place in media order, within the text and never before the one above.
    fn effective_places(&self, total: usize) -> Vec<usize> {
        let mut last = 0;
        self.media
            .iter()
            .map(|id| {
                let place = self.places.get(id).map_or(total, |p| (*p as usize).min(total)).max(last);
                last = place;
                place
            })
            .collect()
    }
}

fn push_text(parts: &mut Vec<Part>, text: &str) {
    let text = text.trim();
    if !text.is_empty() {
        parts.push(Part::Text(text.to_owned()));
    }
}

/// Where each paragraph, a run of lines that are not blank, ends in `text`, in bytes.
fn paragraph_ends(text: &str) -> Vec<usize> {
    let mut ends = Vec::new();
    let (mut offset, mut open) = (0, None);
    for line in text.split_inclusive('\n') {
        if line.trim().is_empty() {
            ends.extend(open.take());
        } else {
            open = Some(offset + line.trim_end().len());
        }
        offset += line.len();
    }
    ends.extend(open);
    ends
}

#[cfg(test)]
mod tests {
    use super::paragraph_ends;

    #[test]
    fn paragraphs_end_before_blank_lines_and_trailing_space() {
        assert_eq!(paragraph_ends(""), Vec::<usize>::new());
        assert_eq!(paragraph_ends("der Hund"), vec![8]);
        assert_eq!(paragraph_ends("der Hund  \n\n\nthe dog\nzwei\n"), vec![8, 25]);
    }
}
