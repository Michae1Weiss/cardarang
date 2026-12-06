// One measure of the Progress tab over a chosen span, as a measure's page in Health: the span's
// number on top and a bar per day, week or month.

import Charts
import SwiftUI

/// What the chart covers, ending today; Coming Up starts today and runs forward instead.
enum Period: String, CaseIterable, Identifiable {
    case week = "W", month = "M", halfYear = "6M", year = "Y"

    var id: Self { self }

    /// The bars: one a day for a week or month, a week each for half a year, a month for a year.
    var bar: Calendar.Component {
        switch self {
        case .week, .month: .day
        case .halfYear: .weekOfYear
        case .year: .month
        }
    }

    var bars: Int {
        switch self {
        case .week: 7
        case .month: 30
        case .halfYear: 26
        case .year: 12
        }
    }
}

/// A study day's answers, dated.
private struct Dated {
    let date: Date
    let day: StudyDay
}

/// The bars of one span: each starts at `date` and sums its days.
private struct Bar: Identifiable {
    let date: Date
    var day = StudyDay(answers: 0, recalls: 0, remembered: 0)
    var id: Date { date }
}

struct MeasurePage: View {
    let measure: Measure
    let library: Library
    @State private var span = Period.week
    @State private var progress: Progress?

    private var calendar: Calendar { .current }
    private var today: Date { calendar.startOfDay(for: .now) }

    var body: some View {
        List {
            Section {
                Picker("Period", selection: $span) {
                    ForEach(spans) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            if let progress {
                Section {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(headline.label).font(.subheadline).foregroundStyle(.secondary)
                        ValueText(value: headline.value, unit: headline.unit)
                        Text(rangeText).font(.subheadline).foregroundStyle(.secondary)
                        chart(progress).frame(height: 220).padding(.top, 12)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        // The periods right under the bar and the chart right under them, as in Health.
        #if os(iOS)
        .listSectionSpacing(12)
        #endif
        .contentMargins(.top, 4, for: .scrollContent)
        .navigationTitle(measure.title)
        .inlineTitle()
        .task { progress = await library.progress() }
    }

    private var spans: [Period] {
        measure == .comingUp ? [.week, .month] : Period.allCases
    }

    // MARK: Past measures

    /// Every study day of `progress`, dated by the calendar day it started on.
    private var dated: [Dated] {
        guard let days = progress?.days else { return [] }
        return days.enumerated().compactMap { index, day in
            calendar.date(byAdding: .day, value: index - days.count + 1, to: today).map { Dated(date: $0, day: day) }
        }
    }

    /// The first day of the span's first bar.
    private func spanStart(_ span: Period) -> Date {
        let current = calendar.dateInterval(of: span.bar, for: today)?.start ?? today
        return calendar.date(byAdding: span.bar, value: -(span.bars - 1), to: current) ?? today
    }

    private func bars() -> [Bar] {
        let start = spanStart(span)
        let end = today.addingTimeInterval(1)
        var bars = (0 ..< span.bars).compactMap { calendar.date(byAdding: span.bar, value: $0, to: start) }.map { Bar(date: $0) }
        for entry in dated where entry.date >= start && entry.date < end {
            guard let bar = calendar.dateInterval(of: span.bar, for: entry.date)?.start,
                  let index = bars.firstIndex(where: { $0.date == bar }) else { continue }
            bars[index].day = StudyDay(
                answers: bars[index].day.answers + entry.day.answers,
                recalls: bars[index].day.recalls + entry.day.recalls,
                remembered: bars[index].day.remembered + entry.day.remembered
            )
        }
        return bars
    }

    /// Days of the span so far, from the first day studied if that is later, for "a day"
    /// averages that a learner who started last week can trust.
    private var daysSoFar: Int {
        let first: Date = dated.first(where: { $0.day.answers > 0 })?.date ?? today
        let from = max(spanStart(span), first)
        return max(1, (calendar.dateComponents([.day], from: from, to: today).day ?? 0) + 1)
    }

    private func total(_ bars: [Bar]) -> Int {
        bars.reduce(0) { $0 + Int($1.day.answers) }
    }

    // MARK: Coming up

    private var comingDays: [(date: Date, cards: Int)] {
        let count = span == .week ? 7 : 30
        return (progress?.coming.prefix(count) ?? []).enumerated().compactMap { index, cards in
            calendar.date(byAdding: .day, value: index, to: today).map { ($0, Int(cards)) }
        }
    }

    // MARK: Text

    private var headline: (label: String, value: String, unit: String) {
        switch measure {
        case .studied:
            let average = Int((Double(total(bars())) / Double(daysSoFar)).rounded())
            return ("Average", "\(average)", average == 1 ? "card a day" : "cards a day")
        case .comingUp:
            let cards = comingDays.reduce(0) { $0 + $1.cards }
            return ("Total", "\(cards)", cards == 1 ? "card" : "cards")
        case .remembered:
            let percent = Recall(bars().map(\.day)).percent
            return ("Remembered", percent.map(String.init) ?? "–", percent == nil ? "" : "%")
        }
    }

    private var rangeText: String {
        let (start, end) = measure == .comingUp
            ? (today, comingDays.last?.date ?? today)
            : (spanStart(span), today)
        return (start ..< end.addingTimeInterval(1)).formatted(.interval.day().month(.abbreviated).year())
    }

    // MARK: Chart

    @ViewBuilder
    private func chart(_ progress: Progress) -> some View {
        switch measure {
        case .studied:
            Chart(bars()) { bar in
                BarMark(x: .value("Date", bar.date, unit: span.bar), y: .value("Cards", bar.day.answers))
                    .foregroundStyle(measure.color.gradient)
            }
            .chartXAxis { axis }
        case .comingUp:
            Chart(comingDays, id: \.date) { day in
                BarMark(x: .value("Date", day.date, unit: .day), y: .value("Cards", day.cards))
                    .foregroundStyle(measure.color.gradient)
            }
            .chartXAxis { axis }
        case .remembered:
            Chart {
                ForEach(bars().filter { $0.day.recalls > 0 }) { bar in
                    BarMark(x: .value("Date", bar.date, unit: span.bar),
                            y: .value("Remembered", Double(bar.day.remembered) / Double(bar.day.recalls) * 100))
                        .foregroundStyle(measure.color.gradient)
                }
                RuleMark(y: .value("Aim", 90))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .foregroundStyle(.secondary)
            }
            .chartYScale(domain: 0 ... 100)
            .chartXScale(domain: spanStart(span) ... (calendar.date(byAdding: span.bar, value: 1, to: today) ?? today))
            .chartXAxis { axis }
        }
    }

    private var axis: some AxisContent {
        AxisMarks(values: .automatic(desiredCount: span == .week ? 7 : 5)) { value in
            AxisGridLine()
            AxisValueLabel {
                if let date = value.as(Date.self) {
                    switch span {
                    case .week: Text(date, format: .dateTime.weekday(.narrow))
                    case .month, .halfYear: Text(date, format: .dateTime.day().month(.abbreviated))
                    case .year: Text(date, format: .dateTime.month(.narrow))
                    }
                }
            }
        }
    }
}
