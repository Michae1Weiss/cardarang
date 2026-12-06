// The Progress tab, after Health's summary: a card of its own per measure, with its latest number
// and a small chart; a card opens the measure over a week, month, half year or year. Recently
// Deleted is a last card apart, as Health ends with "Show All Health Data".

import SwiftUI

/// A measure with a page of its own.
enum Measure: Hashable {
    case studied, comingUp, remembered

    var title: String {
        switch self {
        case .studied: "Studied"
        case .comingUp: "Coming Up"
        case .remembered: "Remembered"
        }
    }

    var systemImage: String {
        switch self {
        case .studied: "rectangle.stack.fill"
        case .comingUp: "calendar"
        case .remembered: "brain.head.profile.fill"
        }
    }

    var color: Color {
        switch self {
        case .studied: .blue
        case .comingUp: .indigo
        case .remembered: .teal
        }
    }
}

struct ProgressPage: View {
    let library: Library
    @State private var progress: Progress?

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if let progress {
                    let today = progress.days.last?.answers ?? 0
                    let tomorrow = progress.coming.dropFirst().first ?? 0
                    let month = Recall(progress.days.suffix(30))
                    NavigationLink(value: Route.measure(.studied)) {
                        MeasureCard(title: Measure.studied.title, systemImage: Measure.studied.systemImage,
                                    color: .blue, when: "Today", value: "\(today)", unit: cards(today)) {
                            MiniBars(values: progress.days.suffix(7).map { Double($0.answers) }, color: .blue)
                        }
                    }
                    NavigationLink(value: Route.measure(.comingUp)) {
                        MeasureCard(title: Measure.comingUp.title, systemImage: Measure.comingUp.systemImage,
                                    color: .indigo, when: "Tomorrow", value: "\(tomorrow)", unit: cards(tomorrow)) {
                            MiniBars(values: progress.coming.dropFirst().prefix(7).map(Double.init), color: .indigo)
                        }
                    }
                    NavigationLink(value: Route.measure(.remembered)) {
                        MeasureCard(title: Measure.remembered.title, systemImage: Measure.remembered.systemImage,
                                    color: .teal, when: "Last 30 Days", value: month.percent.map(String.init) ?? "–",
                                    unit: month.percent == nil ? "" : "%") {
                            MiniBars(values: progress.days.suffix(7).map { day in
                                day.recalls == 0 ? 0 : Double(day.remembered) / Double(day.recalls)
                            }, color: .teal)
                        }
                    }
                    MeasureCard(title: "Streak", systemImage: "flame.fill", color: .orange, when: "Days in a Row",
                                value: "\(progress.streak)", unit: progress.streak == 1 ? "day" : "days",
                                opens: false) { EmptyView() }
                    StagesCard(stages: progress.stages)
                }
                #if os(iOS)
                // The Mac has it in the sidebar.
                NavigationLink(value: Route.trash) {
                    HStack(spacing: 12) {
                        Image(systemName: "trash").foregroundStyle(.secondary)
                        Text("Recently Deleted")
                        Spacer()
                        if library.deletedCount > 0 {
                            Text("\(library.deletedCount)").monospacedDigit().foregroundStyle(.secondary)
                        }
                        Chevron()
                    }
                    .card()
                }
                .padding(.top, 12)
                #endif
            }
            .buttonStyle(CardPress())
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color.groupedBackground)
        .navigationTitle("Progress")
        .inlineLargeTitle()
        .task {
            await library.refresh()
            progress = await library.progress()
        }
    }

    private func cards(_ count: UInt32) -> String {
        count == 1 ? "card" : "cards"
    }
}

/// One measure on its own card, as Health's summary: name and when on top, the number below.
private struct MeasureCard<Trend: View>: View {
    let title: String
    let systemImage: String
    let color: Color
    let when: String
    let value: String
    let unit: String
    var opens = true
    @ViewBuilder let trend: Trend

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 6) {
                Label(title, systemImage: systemImage)
                    .foregroundStyle(color)
                    .fontWeight(.semibold)
                Spacer()
                Text(when).foregroundStyle(.secondary)
                if opens { Chevron() }
            }
            .font(.subheadline)
            HStack(alignment: .bottom) {
                ValueText(value: value, unit: unit)
                Spacer()
                trend.frame(width: 96, height: 34, alignment: .bottom)
            }
        }
        .card()
    }
}

/// How many cards are new, learning and known, as one bar.
private struct StagesCard: View {
    let stages: CardStages

    var body: some View {
        let parts: [(name: String, count: UInt32, color: Color)] = [
            ("Known", stages.known, .green), ("Learning", stages.learning, .orange), ("New", stages.new, Color.newGray),
        ]
        let total = parts.reduce(0) { $0 + $1.count }
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Cards", systemImage: "square.stack.3d.up.fill").foregroundStyle(.green).fontWeight(.semibold)
                Spacer()
            }
            .font(.subheadline)
            ValueText(value: "\(total)", unit: total == 1 ? "card" : "cards")
            if total > 0 {
                GeometryReader { geometry in
                    HStack(spacing: 2) {
                        ForEach(parts.filter { $0.count > 0 }, id: \.name) { part in
                            part.color.frame(width: max(3, (geometry.size.width - 4) * CGFloat(part.count) / CGFloat(total)))
                        }
                    }
                    .clipShape(.capsule)
                }
                .frame(height: 8)
            }
            HStack(spacing: 16) {
                ForEach(parts, id: \.name) { part in
                    HStack(spacing: 5) {
                        Circle().fill(part.color).frame(width: 7, height: 7)
                        Text("\(part.count) \(part.name.lowercased())").monospacedDigit()
                    }
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .card()
    }
}

/// A number in rounded type with its unit smaller and grey after it, as Health writes "34 cards".
struct ValueText: View {
    let value: String
    let unit: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value).font(.title).fontWeight(.semibold).fontDesign(.rounded).monospacedDigit()
            Text(unit).font(.subheadline).fontWeight(.medium).foregroundStyle(.secondary)
        }
    }
}

private struct MiniBars: View {
    let values: [Double]
    let color: Color

    var body: some View {
        let top = max(values.max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                RoundedRectangle(cornerRadius: 2)
                    .fill(value > 0 ? AnyShapeStyle(color.gradient) : AnyShapeStyle(Color.emptyFill))
                    .frame(height: max(4, 34 * value / top))
            }
        }
    }
}

private struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.tertiary)
    }
}

/// Dims a card while it is pressed, as a list row highlights.
private struct CardPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

extension View {
    /// The white rounded surface of a grouped page.
    fileprivate func card() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.groupedSurface, in: .rect(cornerRadius: 24, style: .continuous))
            .contentShape(.rect(cornerRadius: 24, style: .continuous))
    }
}

/// How many recalls were remembered over some days.
struct Recall {
    let recalls: Int
    let remembered: Int

    init(_ days: some Sequence<StudyDay>) {
        recalls = days.reduce(0) { $0 + Int($1.recalls) }
        remembered = days.reduce(0) { $0 + Int($1.remembered) }
    }

    /// `nil` without recalls.
    var percent: Int? {
        recalls == 0 ? nil : Int((Double(remembered) / Double(recalls) * 100).rounded())
    }
}
