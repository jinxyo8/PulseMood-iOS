import PulseMoodCore
import SwiftUI

/// A finished week in two separate parts. It never links them. Rules: docs/algorithms/mood-notes.md.
struct WeekView: View {
    @Environment(AuditModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    @State private var chosen: LocalDay?

    var body: some View {
        // The user's own notes are never shown beside made-up nights, and made-up notes never beside the user's own.
        let fits = model.isSampleData == model.moods.isMadeUp, book = fits ? model.moods.book : MoodBook()
        let trends = model.trends.trends, today = LocalDay(.now, in: .current), weeks = WeekReview.weeks(book, trends, today: today)
        List {
            if model.isSampleData { Section { SampleNote() } }
            if let week = weeks.first(where: { $0.lowerBound == chosen }) ?? weeks.first {
                Section {
                    let picker = Picker("Week", selection: Binding(get: { week.lowerBound }, set: { chosen = $0 })) {
                        ForEach(weeks, id: \.lowerBound) { Text(verbatim: name($0)).tag($0.lowerBound) }
                    }
                    // A menu cuts both dates off when the text is very large. A page of its own has room for them.
                    if size.isAccessibilitySize { picker.pickerStyle(.navigationLink) } else { picker }
                } footer: {
                    Text("Finished weeks, Monday to Sunday.")
                }
                let review = WeekReview(week, book, trends)
                if fits {
                    noted(review.noted)
                } else {
                    Section("What you noted") { Text("Your own notes aren't shown beside sample data.") }
                }
                measured(review.measured)
                Section { Label { Text(verbatim: MoodTexts.app.noLink) } icon: { Image(systemName: "info.circle") }.font(.footnote) }
            } else {
                Section { Text("There is no finished week with a note or a night yet.") }
            }
        }
        .navigationTitle("Weekly look back")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: model.trends.revision) { await model.updateTrends() }
        .coveredWhenAway()
    }

    private func name(_ week: ClosedRange<LocalDay>) -> String {
        "\(TrendTexts.app.shortDate(week.lowerBound)) – \(TrendTexts.app.shortDate(week.upperBound))"
    }

    @ViewBuilder private func noted(_ n: WeekReview.Noted) -> some View {
        let words = MoodTexts.app
        Section {
            row("Days with a note", words.days(n.days))
            row("Days without a note", words.days(7 - n.days))
            if n.isEnough {
                ForEach(MoodWord.allCases.filter { n.words[$0] != nil }, id: \.self) { row(verbatim: words.name($0), words.days(n.words[$0] ?? 0)) }
                ForEach(n.sortedLabels, id: \.label) { row(verbatim: words.name($0.label), words.days($0.days)) }
            } else {
                Text("A summary needs notes on at least \(WeekReview.needed) days. Your notes are all in the list.")
            }
        } header: {
            Text("What you noted")
        } footer: {
            if n.isEnough { Text("Counted in days. A day with several notes can count for several words, so the numbers can add up to more than 7.") }
        }
    }

    @ViewBuilder private func measured(_ m: WeekReview.Measured?) -> some View {
        let words = RecoveryTexts.app
        Section {
            if let m {
                row("Nights with a result", words.nights(m.nights))
                row("Nights without a result", words.nights(m.without))
                if m.notCalculated > 0 { row("Not calculated", words.nights(m.notCalculated)) }
                if m.isEnough {
                    ForEach(OvernightRecovery.State.allCases.filter { m.states[$0] != nil }, id: \.self) { row(verbatim: words.title($0), words.nights(m.states[$0] ?? 0)) }
                } else {
                    Text("A summary needs at least \(WeekReview.needed) nights with a result.")
                }
                ForEach(OvernightRecovery.Cause.allCases.filter { m.causes[$0] != nil }, id: \.self) { cause in
                    row(verbatim: words.cause(cause), words.nights(m.causes[cause] ?? 0))
                }
            } else if model.trends.isCalculating {
                HStack(spacing: 12) { ProgressView(); Text("Calculating trends") }
            } else if model.trends.problem == .failed {
                Text("The nights couldn't be calculated.")
                Button("Try again") { model.trends.invalidate() }
            } else {
                Text("Nothing was measured for this week, or there is no on-device record.")
            }
        } header: {
            Text("What your watch measured")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("A night belongs to the day you woke up.")
                if m?.causes.isEmpty == false { Text("A night can have more than one reason.") }
            }
        }
        if let m, m.isEnough {
            ForEach(OvernightRecovery.signals, id: \.self) { signal in
                Section {
                    row("Could be compared", String(localized: "\(m.available(signal)) of \(m.nights) nights with a result"))
                    ForEach(OvernightRecovery.Direction.allCases.filter { m.directions[signal]?[$0] != nil }, id: \.self) { direction in
                        row(verbatim: words.short(direction, signal), words.nights(m.directions[signal]?[direction] ?? 0))
                    }
                } header: {
                    Text(verbatim: TrendTexts.app.name(signal))
                }
            }
        }
    }

    private func row(_ title: LocalizedStringKey, _ value: String) -> some View {
        LabeledContent { Text(verbatim: value).monospacedDigit() } label: { Text(title) }
    }
    private func row(verbatim title: String, _ value: String) -> some View {
        LabeledContent { Text(verbatim: value).monospacedDigit() } label: { Text(verbatim: title) }
    }
}
