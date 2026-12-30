import PulseMoodCore
import SwiftUI

extension RecoveryTexts {
    static var app: RecoveryTexts { RecoveryTexts(.app) }
}

/// Counts the results of past nights, so that the user can choose the limit. Nothing can be shared from here.
/// What is counted: docs/algorithms/overnight-recovery.md.
struct RecoveryCalibrationView: View {
    @Environment(AuditModel.self) private var model
    @State private var period = 90
    @State private var limit = 1.0
    @State private var other = 1.5

    var body: some View {
        List {
            TrendsNotice()
            if let trends = model.trends.trends {
                Section {
                    Text("How often each result would have appeared on your past nights. The limit says how far a signal has to be from your usual before it counts.")
                    Picker("Period", selection: $period) {
                        ForEach(RecoveryCalibration.periods, id: \.self) { Text("\($0) days").tag($0) }
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text("Up to yesterday. \(TrendTexts.app.rebuiltNote)")
                }
                results(RecoveryCalibration(trends, last: period))
            }
        }
        // A limit is never compared with itself.
        .onChange(of: limit) { old, new in if other == new { other = old } }
        .navigationTitle("Recovery results")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: model.trends.revision) { await model.updateTrends() }
    }

    @ViewBuilder private func results(_ c: RecoveryCalibration) -> some View {
        let words = RecoveryTexts.app
        Section {
            row("All nights", "\(c.total)")
            row("With a main sleep", words.share(c.recorded, of: c.total))
            row("With a result, of all nights", words.share(c.judged, of: c.total))
            row("With a result, of nights with sleep", words.share(c.judged, of: c.recorded))
            row("Based on good data", words.share(c.judged - c.lessCertain, of: c.judged))
            row("Based on limited data", words.share(c.lessCertain, of: c.judged))
            row("Without a usable sleep duration", words.share(c.withoutSleepDuration, of: c.judged))
        } header: {
            Text("Nights")
        } footer: {
            Text(words.evidence(c.evidence))
        }
        Section {
            ForEach(OvernightRecovery.State.allCases.filter { $0 != .notEnoughData }, id: \.self) { state in
                SideBySideRow(title: words.title(state), values: c.counts.map { (words.limit($0.limit), words.percent($0.nights[state] ?? 0, of: c.judged)) })
            }
            SideBySideRow(title: String(localized: "Another result than the night before"),
                      values: c.counts.map { (words.limit($0.limit), words.percent($0.changed, of: c.pairs)) })
        } header: {
            Text("All limits side by side")
        } footer: {
            Text("In percent of the nights with a result. The last row counts only nights that directly follow each other: \(c.pairs) of them.")
        }
        if let count = c.counts.first(where: { $0.limit == limit }) {
            Section {
                limits("Limit", $limit, RecoveryCalibration.limits)
                ForEach(OvernightRecovery.State.allCases, id: \.self) { state in
                    let nights = count.nights[state] ?? 0
                    LabeledContent {
                        Text(words.share(nights, of: state == .notEnoughData ? c.total : c.judged)).monospacedDigit()
                    } label: {
                        Text(words.title(state))
                        if nights > 0 { Text("Longest run: \(words.nights(count.longest[state] ?? 0))") }
                    }
                }
                row("More, then less the next night", "\(count.moreToLess)")
                row("Less, then more the next night", "\(count.lessToMore)")
            } header: {
                Text("One limit in detail")
            } footer: {
                Text("A night without a result ends a run.")
            }
            Section("When one signal changed") {
                ForEach(OvernightRecovery.signals, id: \.self) { signal in
                    row(verbatim: TrendTexts.app.name(signal), words.share(count.single[signal] ?? 0, of: count.nights[.oneSignal] ?? 0))
                }
            }
            Section {
                limits("Compared with", $other, RecoveryCalibration.limits.filter { $0 != limit })
                let moves = c.moves(from: limit, to: other), all = moves.reduce(0) { $0 + $1.nights }
                row("Nights with another result", words.share(all, of: c.judged))
                ForEach(moves, id: \.self) { row(verbatim: words.move($0), words.nights($0.nights)) }
            } header: {
                Text("With another limit")
            } footer: {
                Text("From the result with the limit above to the one with this limit.")
            }
        }
        if !c.causes.isEmpty {
            Section {
                ForEach(RecoveryCalibration.Cause.allCases.filter { c.causes[$0] != nil }, id: \.self) { cause in
                    row(verbatim: words.cause(cause), words.nights(c.causes[cause] ?? 0))
                }
            } header: {
                Text("Why nights have no result")
            } footer: {
                Text("A night can have more than one reason.")
            }
        }
        Section {
            Text("PulseMood only counts here. It doesn't choose a limit, and it doesn't save or share these numbers.")
                .font(.footnote)
        }
    }

    private func limits(_ title: LocalizedStringKey, _ choice: Binding<Double>, _ all: [Double]) -> some View {
        Picker(title, selection: choice) {
            ForEach(all, id: \.self) { Text(verbatim: RecoveryTexts.app.limit($0)).tag($0) }
        }
    }

    private func row(_ title: LocalizedStringKey, _ value: String) -> some View {
        LabeledContent { Text(verbatim: value).monospacedDigit() } label: { Text(title) }
    }
    private func row(verbatim title: String, _ value: String) -> some View {
        LabeledContent { Text(verbatim: value).monospacedDigit() } label: { Text(verbatim: title) }
    }
}

/// One line of numbers below its title, with a caption above each number.
struct SideBySideRow: View {
    @Environment(\.dynamicTypeSize) private var size
    let title: String
    let values: [(caption: String, number: String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: title)
            // Below each other with large text.
            let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            layout {
                ForEach(values, id: \.caption) { value in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: value.caption).font(.caption).foregroundStyle(.secondary)
                        Text(verbatim: value.number).monospacedDigit()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
