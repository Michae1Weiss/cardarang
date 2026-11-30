// Card text drawn from the blocks the core parses (ADR 0007): paragraphs, list items and code.

import SwiftUI

struct MarkdownText: View {
    /// Consecutive list items form one run, aligned on their markers and centred as a whole.
    private let runs: [[Block]]

    init(_ text: String) {
        var runs: [[Block]] = []
        for block in parseMarkdown(text: text) {
            if case .listItem = block, case .listItem = runs.last?.last {
                runs[runs.count - 1].append(block)
            } else {
                runs.append([block])
            }
        }
        self.runs = runs
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(runs.enumerated()), id: \.offset) { _, run in
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(run.enumerated()), id: \.offset) { _, block in
                        Self.view(block)
                    }
                }
            }
        }
        .multilineTextAlignment(.leading)
    }

    @ViewBuilder
    private static func view(_ block: Block) -> some View {
        switch block {
        case let .paragraph(spans):
            Text(attributed(spans))
        case let .listItem(marker, depth, spans):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                switch marker {
                case .bullet: Text("•")
                case let .number(value): Text("\(value).")
                }
                Text(attributed(spans))
            }
            .multilineTextAlignment(.leading)
            .padding(.leading, CGFloat(depth) * 20)
        case let .code(text):
            Text(text)
                .monospaced()
                .multilineTextAlignment(.leading)
                .padding(8)
                .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 8))
        }
    }

    /// The text without styles, for VoiceOver.
    static func plain(_ text: String) -> String {
        parseMarkdown(text: text).map { block in
            switch block {
            case let .paragraph(spans), let .listItem(_, _, spans): spans.map(\.text).joined()
            case let .code(text): text
            }
        }
        .joined(separator: "\n")
    }

    /// Code wraps only where punctuation meets a name, never with a hyphen inside a name
    /// (`Hash-Map`) or between brackets (`>>`): a zero-width space allows a break there, a word
    /// joiner between other characters forbids one.
    private static func unhyphenated(_ code: String) -> String {
        var result = ""
        var previous: Character?
        for character in code {
            if let previous {
                let mark = { (c: Character) in c.isPunctuation || c.isSymbol }
                if mark(previous) && !mark(character) && !character.isWhitespace {
                    result.append("\u{200B}")
                } else if !previous.isWhitespace && !character.isWhitespace {
                    result.append("\u{2060}")
                }
            }
            result.append(character)
            previous = character
        }
        return result
    }

    private static func attributed(_ spans: [Span]) -> AttributedString {
        var result = AttributedString()
        for span in spans {
            var part = AttributedString(span.style.code ? unhyphenated(span.text) : span.text)
            var intent: InlinePresentationIntent = []
            if span.style.bold { intent.insert(.stronglyEmphasized) }
            if span.style.italic { intent.insert(.emphasized) }
            if span.style.code {
                intent.insert(.code)
            }
            if span.style.strikethrough { intent.insert(.strikethrough) }
            part.inlinePresentationIntent = intent
            if span.style.underline { part.swiftUI.underlineStyle = .single }
            result += part
        }
        return result
    }
}
