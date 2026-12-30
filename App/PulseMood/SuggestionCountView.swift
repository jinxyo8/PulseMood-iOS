import PulseMoodCore
import SwiftUI

/// Counts when the app would have suggested a minute of breathing. It only counts: nothing is suggested, saved or shared.
/// Rules: docs/algorithms/breathing-and-reminders.md.
struct SuggestionCountView: View {
    @Environment(AuditModel.self) private var model
    @State private var period = 90
    @State private var timings: Timings?

    /// Looking back takes a while, so only the newest suggestions are looked at.
    private static let looked = 5

    private struct Request: Hashable { var period: Int, revision: Int, attempt: Int, isReady: Bool, day: LocalDay? }
    private struct Timings { var revision: Int, days: [LocalDay], result: Result<[SuggestionCount.Timing], any Error> }

    var body: some View {
        List {
            TrendsNotice()
            if let trends = model.trends.trends {
                Section {
                    Text("When PulseMood would have suggested a minute of breathing because of your nights. It only counts here. You never get such a suggestion.")
                    Picker("Period", selection: $period) {
                        ForEach(RecoveryCalibration.periods, id: \.self) { Text("\($0) days").tag($0) }
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text("Up to yesterday. \(TrendTexts.app.rebuiltNote)")
                }
                results(SuggestionCount(.proposed, trends, last: period), SuggestionCount(.stricter, trends, last: period))
            }
        }
        .navigationTitle("Breathing suggestions")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: model.trends.revision) { await model.updateTrends() }
        .task(id: Request(period: period, revision: model.trends.revision, attempt: model.trends.attempt, isReady: model.trends.isCurrent, day: model.trends.trends?.today)) { await look() }
    }

    @ViewBuilder private func results(_ two: SuggestionCount, _ three: SuggestionCount) -> some View {
        let words = RecoveryTexts.app
        Section {
            row("All nights", "\(two.total)")
            row("Nights that could be judged", words.share(two.eligible, of: two.total))
        } header: {
            Text("Nights")
        } footer: {
            Text("The night and the two before it all need a result, and the last one has to be based on good data.")
        }
        Section {
            both("Before any pause", two.candidates, three.candidates)
            both("Held back: less than 7 days after the last one", two.inPause, three.inPause)
            both("Held back: already 4 in 30 days", two.overLimit, three.overLimit)
            both("Suggestions left", two.suggestions.count, three.suggestions.count)
            both("Most nights in a row without one", two.longestWithout, three.longestWithout)
        } header: {
            Text("Two rules side by side")
        } footer: {
            Text("The last night was “less than usual”, and so were one or both of the two nights before it.")
        }
        Section {
            let days = newest(two)
            if days.isEmpty {
                Text("There was no suggestion in this period.")
            } else if let timings, timings.revision == model.trends.revision, timings.days == days {
                switch timings.result {
                case .success(let all):
                    ForEach(Array(zip(days, all)), id: \.0) { day, timing in
                        LabeledContent { Text(name(timing)) } label: { Text(verbatim: TrendTexts.app.shortDate(day)) }
                    }
                case .failure:
                    Text("This couldn't be worked out.")
                }
            } else {
                HStack(spacing: 12) { ProgressView(); Text("Looking back") }
            }
        } header: {
            Text("What was known on that day")
        } footer: {
            Text("Whether the three nights already met the rule with 2 of 3 by the end of that day, for the newest suggestions. It doesn't say that a suggestion could have been sent. Late data never leads to one afterwards.")
        }
        Section {
            Text("A higher or lower number doesn't show that breathing helps, or that you need it. PulseMood doesn't save or share these numbers.")
                .font(.footnote)
        }
    }

    private func newest(_ count: SuggestionCount) -> [LocalDay] { count.suggestions.suffix(Self.looked).reversed() }

    private func look() async {
        guard let trends = model.trends.trends, model.trends.isCurrent else { return }
        let days = newest(SuggestionCount(.proposed, trends, last: period)), revision = model.trends.revision
        guard !days.isEmpty, timings?.revision != revision || timings?.days != days,
              let result = await model.suggestionTimings(days), !Task.isCancelled, revision == model.trends.revision else { return }
        timings = Timings(revision: revision, days: days, result: result)
    }

    private func name(_ timing: SuggestionCount.Timing) -> LocalizedStringKey {
        switch timing {
        case .eligible: "Rule was met then"
        case .notEligible: "Rule wasn't met then"
        case .beforeTheRecord: "Before the record began"
        case .unknown: "Can't be determined"
        }
    }

    private func both(_ title: LocalizedStringResource, _ two: Int, _ three: Int) -> some View {
        SideBySideRow(title: String(localized: title), values: [
            (String(localized: "2 of 3 nights"), "\(two)"), (String(localized: "3 of 3 nights"), "\(three)"),
        ])
    }

    private func row(_ title: LocalizedStringKey, _ value: String) -> some View {
        LabeledContent { Text(verbatim: value).monospacedDigit() } label: { Text(title) }
    }
}
