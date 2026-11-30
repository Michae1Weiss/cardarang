// The Progress tab, after Health's summary: one row per measure with today's number and a small
// chart; a row opens the measure over a week, month, half year or year. Recently Deleted sits
// under Utilities, as Photos keeps it apart from the library.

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
        case .remembered: "brain.head.profile"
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
        List {
            if let progress {
                Section {
                    NavigationLink(value: Route.measure(.studied)) {
                        SummaryRow(measure: .studied, when: "Today",
                                   value: "\(progress.days.last?.answers ?? 0)", unit: cards(progress.days.last?.answers)) {
                            MiniBars(values: progress.days.suffix(7).map { Double($0.answers) }, color: .blue)
                        }
                    }
                    NavigationLink(value: Route.measure(.comingUp)) {
                        SummaryRow(measure: .comingUp, when: "Tomorrow",
                                   value: "\(progress.coming.dropFirst().first ?? 0)", unit: cards(progress.coming.dropFirst().first)) {
                            MiniBars(values: progress.coming.dropFirst().prefix(7).map(Double.init), color: .indigo)
                        }
                    }
                    NavigationLink(value: Route.measure(.remembered)) {
                        let month = Recall(progress.days.suffix(30))
                        SummaryRow(measure: .remembered, when: "Last 30 Days",
                                   value: month.percent.map { "\($0)" } ?? "–", unit: month.percent == nil ? "" : "%") {
                            EmptyView()
                        }
                    }
                    StreakRow(days: Int(progress.streak))
                    StagesRow(stages: progress.stages)
                }
            }
            Section("Utilities") {
                NavigationLink(value: Route.trash) {
                    HStack {
                        Label("Recently Deleted", systemImage: "trash")
                        Spacer()
                        if library.deletedCount > 0 {
                            Text("\(library.deletedCount)").monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Progress")
        .task {
            await library.refresh()
            progress = await library.progress()
        }
    }
}

private func cards(_ count: UInt32?) -> String {
    count == 1 ? "card" : "cards"
}

/// A measure's name and when its number is from, then the number, as a row of Health's summary.
private struct SummaryRow<Trend: View>: View {
    let measure: Measure
    let when: String
    let value: String
    let unit: String
    @ViewBuilder let trend: Trend

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(measure.title, systemImage: measure.systemImage)
                    .foregroundStyle(measure.color)
                    .fontWeight(.semibold)
                Spacer()
                Text(when).foregroundStyle(.secondary)
            }
            .font(.subheadline)
            HStack(alignment: .bottom) {
                ValueText(value: value, unit: unit)
                Spacer()
                trend.frame(width: 84, height: 30, alignment: .bottom)
            }
        }
        .padding(.vertical, 2)
    }
}

/// A number with its unit in smaller grey type after it, as Health writes "34 cards".
struct ValueText: View {
    let value: String
    let unit: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value).font(.title2).fontWeight(.semibold).monospacedDigit()
            Text(unit).font(.subheadline).foregroundStyle(.secondary)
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
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(value > 0 ? AnyShapeStyle(color.gradient) : AnyShapeStyle(Color(.systemGray5)))
                    .frame(height: max(3, 30 * value / top))
            }
        }
    }
}

private struct StreakRow: View {
    let days: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Streak", systemImage: "flame.fill").foregroundStyle(.orange).fontWeight(.semibold)
                Spacer()
                Text("Days in a Row").foregroundStyle(.secondary)
            }
            .font(.subheadline)
            ValueText(value: "\(days)", unit: days == 1 ? "day" : "days")
        }
        .padding(.vertical, 2)
    }
}

private struct StagesRow: View {
    let stages: CardStages

    var body: some View {
        let parts: [(String, UInt32, Color)] = [
            ("known", stages.known, .green), ("learning", stages.learning, .orange), ("new", stages.new, Color(.systemGray4)),
        ]
        let total = parts.reduce(0) { $0 + $1.1 }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Cards", systemImage: "square.stack.3d.up.fill").foregroundStyle(.green).fontWeight(.semibold)
                Spacer()
                Text("\(total)").foregroundStyle(.secondary).monospacedDigit()
            }
            .font(.subheadline)
            if total > 0 {
                GeometryReader { geometry in
                    HStack(spacing: 2) {
                        ForEach(parts.filter { $0.1 > 0 }, id: \.0) { part in
                            part.2.frame(width: max(2, (geometry.size.width - 4) * CGFloat(part.1) / CGFloat(total)))
                        }
                    }
                    .clipShape(.capsule)
                }
                .frame(height: 8)
            }
            Text(parts.map { "\($0.1) \($0.0)" }.joined(separator: " · "))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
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
