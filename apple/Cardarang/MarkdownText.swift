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

    private static func attributed(_ spans: [Span]) -> AttributedString {
        var result = AttributedString()
        for span in spans {
            var part = AttributedString(span.text)
            var intent: InlinePresentationIntent = []
            if span.style.bold { intent.insert(.stronglyEmphasized) }
            if span.style.italic { intent.insert(.emphasized) }
            if span.style.code { intent.insert(.code) }
            if span.style.strikethrough { intent.insert(.strikethrough) }
            part.inlinePresentationIntent = intent
            if span.style.underline { part.swiftUI.underlineStyle = .single }
            result += part
        }
        return result
    }
}
