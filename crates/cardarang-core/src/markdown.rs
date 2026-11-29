//! Card text: the Markdown subset of ADR 0007, parsed into blocks of styled spans that every
//! front end draws the same way. Anything outside the subset keeps its text, unstyled.
//! Rules: docs/adr/0007-content-model.md

use pulldown_cmark::{Event, Options, Parser, Tag, TagEnd};

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct RichText {
    pub blocks: Vec<Block>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Block {
    Paragraph(Vec<Span>),
    /// One list item; nested lists are flattened, `depth` 0 being the outermost.
    ListItem { marker: ListMarker, depth: u32, spans: Vec<Span> },
    Code(String),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ListMarker {
    Bullet,
    Number(u64),
}

/// A run of text in one style. Line breaks inside a block are `\n` in `text`.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Span {
    pub text: String,
    pub style: Style,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Style {
    pub bold: bool,
    pub italic: bool,
    pub underline: bool,
    pub strikethrough: bool,
    pub code: bool,
}

impl RichText {
    pub fn parse(markdown: &str) -> Self {
        let mut builder = Builder::default();
        for event in Parser::new_ext(markdown, Options::ENABLE_STRIKETHROUGH) {
            builder.event(event);
        }
        builder.flush();
        RichText { blocks: builder.blocks }
    }

    /// The text without any formatting, blocks separated by newlines; for search and
    /// duplicate checks.
    pub fn plain_text(&self) -> String {
        let block_text = |block: &Block| match block {
            Block::Paragraph(spans) | Block::ListItem { spans, .. } => {
                spans.iter().map(|s| s.text.as_str()).collect::<String>()
            }
            Block::Code(code) => code.clone(),
        };
        self.blocks.iter().map(block_text).collect::<Vec<_>>().join("\n")
    }
}

#[derive(Default)]
struct Builder {
    blocks: Vec<Block>,
    spans: Vec<Span>,
    item: Option<(ListMarker, u32)>,
    /// One entry per open list: the number of its next item, `None` for bullets.
    lists: Vec<Option<u64>>,
    code: Option<String>,
    bold: u32,
    italic: u32,
    underline: u32,
    strikethrough: u32,
}

impl Builder {
    fn event(&mut self, event: Event) {
        match event {
            Event::Start(tag) => self.start(tag),
            Event::End(tag) => self.end(tag),
            Event::Text(text) => match &mut self.code {
                Some(code) => code.push_str(&text),
                None => self.push(&text, false),
            },
            Event::Code(text) => self.push(&text, true),
            Event::SoftBreak | Event::HardBreak => self.push("\n", false),
            Event::InlineHtml(html) => match html.trim().to_ascii_lowercase().as_str() {
                "<u>" => self.underline += 1,
                "</u>" => self.underline = self.underline.saturating_sub(1),
                _ => self.push(&html, false),
            },
            Event::Html(html) => self.push(html.trim_end_matches('\n'), false),
            Event::Rule => self.flush(),
            _ => {}
        }
    }

    fn start(&mut self, tag: Tag) {
        match tag {
            Tag::Paragraph | Tag::Heading { .. } | Tag::HtmlBlock | Tag::BlockQuote(_) => {
                if self.item.is_some() {
                    // A second paragraph inside one list item continues that item.
                    if !self.spans.is_empty() {
                        self.push("\n", false);
                    }
                } else {
                    self.flush();
                }
            }
            Tag::List(first) => {
                self.flush();
                self.lists.push(first);
            }
            Tag::Item => {
                self.flush();
                let depth = self.lists.len().saturating_sub(1) as u32;
                let marker = match self.lists.last_mut() {
                    Some(Some(next)) => {
                        *next += 1;
                        ListMarker::Number(*next - 1)
                    }
                    _ => ListMarker::Bullet,
                };
                self.item = Some((marker, depth));
            }
            Tag::CodeBlock(_) => {
                self.flush();
                self.code = Some(String::new());
            }
            Tag::Emphasis => self.italic += 1,
            Tag::Strong => self.bold += 1,
            Tag::Strikethrough => self.strikethrough += 1,
            _ => {}
        }
    }

    fn end(&mut self, tag: TagEnd) {
        match tag {
            TagEnd::Paragraph | TagEnd::Heading(_) | TagEnd::HtmlBlock | TagEnd::BlockQuote(_) => {
                if self.item.is_none() {
                    self.flush();
                }
            }
            TagEnd::Item => {
                self.flush();
                self.item = None;
            }
            TagEnd::List(_) => {
                self.lists.pop();
            }
            TagEnd::CodeBlock => {
                if let Some(code) = self.code.take() {
                    self.blocks.push(Block::Code(code.trim_end_matches('\n').to_owned()));
                }
            }
            TagEnd::Emphasis => self.italic = self.italic.saturating_sub(1),
            TagEnd::Strong => self.bold = self.bold.saturating_sub(1),
            TagEnd::Strikethrough => self.strikethrough = self.strikethrough.saturating_sub(1),
            _ => {}
        }
    }

    fn push(&mut self, text: &str, code: bool) {
        let style = Style {
            bold: self.bold > 0,
            italic: self.italic > 0,
            underline: self.underline > 0,
            strikethrough: self.strikethrough > 0,
            code,
        };
        match self.spans.last_mut() {
            Some(last) if last.style == style => last.text.push_str(text),
            _ => self.spans.push(Span { text: text.to_owned(), style }),
        }
    }

    /// Ends the open paragraph or list item. A nested list ends its parent item's text
    /// here, and the parent's marker is not repeated for the text after it.
    fn flush(&mut self) {
        let spans = std::mem::take(&mut self.spans);
        if spans.iter().all(|s| s.text.trim().is_empty()) {
            return;
        }
        self.blocks.push(match self.item.take() {
            Some((marker, depth)) => Block::ListItem { marker, depth, spans },
            None => Block::Paragraph(spans),
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn span(text: &str, style: Style) -> Span {
        Span { text: text.to_owned(), style }
    }

    const PLAIN: Style =
        Style { bold: false, italic: false, underline: false, strikethrough: false, code: false };

    #[test]
    fn styles_combine_and_underline_comes_from_the_u_tag() {
        let text = RichText::parse("a **b *c*** <u>d</u> ~~e~~ `f`");
        let bold = Style { bold: true, ..PLAIN };
        assert_eq!(
            text.blocks,
            vec![Block::Paragraph(vec![
                span("a ", PLAIN),
                span("b ", bold),
                span("c", Style { italic: true, ..bold }),
                span(" ", PLAIN),
                span("d", Style { underline: true, ..PLAIN }),
                span(" ", PLAIN),
                span("e", Style { strikethrough: true, ..PLAIN }),
                span(" ", PLAIN),
                span("f", Style { code: true, ..PLAIN }),
            ])]
        );
    }

    #[test]
    fn a_single_newline_is_a_line_break() {
        let text = RichText::parse("der Apfel\nthe apple");
        assert_eq!(text.blocks, vec![Block::Paragraph(vec![span("der Apfel\nthe apple", PLAIN)])]);
    }

    #[test]
    fn other_html_stays_literal_text() {
        let text = RichText::parse("<b>x</b> <script>y</script>");
        assert_eq!(text.plain_text(), "<b>x</b> <script>y</script>");
    }

    #[test]
    fn nested_lists_are_flattened_with_depth_and_numbers() {
        let text = RichText::parse("3. one\n4. two\n   - inner\n\nafter");
        assert_eq!(
            text.blocks,
            vec![
                Block::ListItem { marker: ListMarker::Number(3), depth: 0, spans: vec![span("one", PLAIN)] },
                Block::ListItem { marker: ListMarker::Number(4), depth: 0, spans: vec![span("two", PLAIN)] },
                Block::ListItem { marker: ListMarker::Bullet, depth: 1, spans: vec![span("inner", PLAIN)] },
                Block::Paragraph(vec![span("after", PLAIN)]),
            ]
        );
    }

    #[test]
    fn code_blocks_keep_their_text_and_headings_become_paragraphs() {
        let text = RichText::parse("# Title\n\n```\nlet x = 1;\n```");
        assert_eq!(
            text.blocks,
            vec![Block::Paragraph(vec![span("Title", PLAIN)]), Block::Code("let x = 1;".into())]
        );
    }

    #[test]
    fn empty_text_has_no_blocks() {
        assert!(RichText::parse("  \n\n ").blocks.is_empty());
    }
}
