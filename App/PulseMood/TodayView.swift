import PulseMoodCore
import SwiftUI

/// The last night in one line, how certain that is, and which signals say so. Rules: docs/algorithms/today-screen.md.
struct TodayView: View {
    @Environment(AuditModel.self) private var model
    @Environment(ReminderTaps.self) private var taps
    @State private var clock = Date.now
    @State private var path = TodayView.startPath
    /// Opens the page where the record is started.
    let openOverview: () -> Void

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if model.isSampleData { Section { SampleNote() } }
                if model.isDeletionPending {
                    Section { Label("The saved data is being deleted.", systemImage: "trash") }
                } else if let snapshot = model.today.snapshot {
                    if snapshot.phase(at: clock) != .nothingNew {
                        ResultSection(snapshot: snapshot, now: clock)
                    } else {
                        NothingNewSection(snapshot: snapshot, now: clock)
                    }
                    if let trends = model.trends.trends { BackgroundSection(trends: trends, now: clock) }
                    UpdateSection(snapshot: snapshot)
                } else if let problem = model.trends.problem {
                    let words = TrendTexts.app.problem(problem)
                    Section {
                        Text(words.title).font(.headline)
                        Text(words.text).foregroundStyle(.secondary)
                        if problem == .noRecord { Button("Go to Overview", action: openOverview) }
                    }
                } else {
                    Section { HStack(spacing: 12) { ProgressView(); Text("Looking at last night") } }
                }
                // Always here, whatever the result says.
                Section { NavigationLink(value: BreathePage()) { Label("Breathe for a minute", systemImage: "wind") } }
                Section { Label(TrendTexts.app.notice, systemImage: "info.circle").font(.footnote) }
            }
            .navigationTitle("Today")
            .navigationDestination(for: TrendDay.self) { DayView(signal: $0.signal, day: $0.day) }
            .navigationDestination(for: BreathePage.self) { _ in BreatheView() }
        }
        .onChange(of: taps.wantsToBreathe, initial: true) { _, wants in
            guard wants else { return }
            path = NavigationPath([BreathePage()])
            taps.wantsToBreathe = false
        }
        .modifier(KeepsTrends(clock: $clock))
    }
}

extension TodayView {
    /// For the screenshot step: `-breathe YES`.
    private static var startPath: NavigationPath {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "breathe") { return NavigationPath([BreathePage()]) }
        #endif
        return NavigationPath()
    }
}

private struct ResultSection: View {
    @Environment(AuditModel.self) private var model
    @AppStorage("tone") private var tone = Tone.plain
    let snapshot: RecoverySnapshot
    let now: Date

    var body: some View {
        let words = RecoveryTexts.app
        if let state = snapshot.state, let night = snapshot.night {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    ResultCharacter(snapshot: snapshot, now: now)
                    Text(verbatim: words.night(night, isLast: snapshot.phase(at: now) == .lastNight, locale: .current))
                        .font(.subheadline).foregroundStyle(Color.explanation)
                    Text(verbatim: words.title(state)).font(.title.bold())
                    if model.today.isFromEarlier { Text("Previous result").font(.subheadline).foregroundStyle(Color.explanation) }
                    if snapshot.certainty == .medium { Label(words.limitedData, systemImage: "circle.lefthalf.filled").font(.subheadline) }
                    Text(verbatim: words.meaning(state))
                    if let line = tone.line(for: snapshot, isEarlier: model.today.isFromEarlier, now: now, .app) {
                        Text(verbatim: line).foregroundStyle(Color.explanation)
                    }
                    ForEach(snapshot.causes, id: \.self) { Text(verbatim: words.cause($0)).foregroundStyle(Color.explanation) }
                }
                .padding(.vertical, 4)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("todayResult")
                ForEach(snapshot.readings, id: \.signal) { reading in
                    // The page of the day needs the trends. Before they are there, the row is only text.
                    if model.trends.trends == nil {
                        ReadingRow(reading: reading)
                    } else {
                        NavigationLink(value: TrendDay(signal: reading.signal, day: night)) { ReadingRow(reading: reading) }
                    }
                }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: words.nightsVary)
                    Text(verbatim: words.comparedWith)
                }
                .foregroundStyle(Color.explanation)
            }
        }
    }
}

/// Above the words, unless it is turned off.
private struct ResultCharacter: View {
    @Environment(AuditModel.self) private var model
    @AppStorage("showsCharacter") private var isShown = true
    let snapshot: RecoverySnapshot
    let now: Date

    var body: some View {
        if isShown {
            CompanionView(companion: Companion(snapshot, isEarlier: model.today.isFromEarlier, now: now))
                .frame(width: 96, height: 96)
                .frame(maxWidth: .infinity)
        }
    }
}

private struct ReadingRow: View {
    let reading: RecoverySnapshot.Reading

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: TrendTexts.app.name(reading.signal))
                Text(verbatim: RecoveryTexts.app.direction(reading.direction, reading.signal)).font(.subheadline).foregroundStyle(Color.explanation)
            }
            .fixedSize(horizontal: false, vertical: true)
        } icon: {
            // Neither good nor bad, so no colours.
            Image(systemName: symbol).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch reading.direction {
        case .clearlyHigher: "arrow.up"
        case .clearlyLower: "arrow.down"
        case .similar: "equal"
        case nil: "questionmark"
        }
    }
}

/// Never "all normal": what is missing, and since when.
private struct NothingNewSection: View {
    @Environment(AuditModel.self) private var model
    let snapshot: RecoverySnapshot
    let now: Date

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                ResultCharacter(snapshot: snapshot, now: now)
                Text(verbatim: RecoveryTexts.app.noNewNight).font(.title.bold())
                if let trends = model.trends.trends, let today = trends[.sleepDuration, trends.today], today.baseline.observation.missing != nil {
                    Text(verbatim: TrendTexts.app.noValue(today.baseline.observation))
                }
                Text("A night counts once your Apple Watch has recorded your sleep and Health on this iPhone has it. Older nights are in Trends.")
                    .foregroundStyle(Color.explanation)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("todayResult")
        }
    }
}

/// Resting heart rate and regularity. They don't count, because one may still change and the other is about 14 nights.
private struct BackgroundSection: View {
    let trends: Trends
    let now: Date

    var body: some View {
        let words = TrendTexts.app
        Section {
            ForEach([Signal.restingHeartRate, .sleepRegularity], id: \.self) { signal in
                if let newest = trends.newest(signal), let value = newest.value {
                    NavigationLink(value: TrendDay(signal: signal, day: newest.baseline.day)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: words.name(signal))
                            Text(verbatim: words.value(value, signal)).monospacedDigit()
                            Text(verbatim: words.recency(Recency(signal, newest.baseline.day, now: now, zone: .current), newest))
                                .font(.footnote).foregroundStyle(Color.explanation)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        } header: {
            Text("Background")
        } footer: {
            Text("These don't change the result above.")
        }
    }
}

private struct UpdateSection: View {
    @Environment(AuditModel.self) private var model
    let snapshot: RecoverySnapshot

    var body: some View {
        Section {
            if let read = snapshot.healthReadAt {
                LabeledContent("Health read", value: read.formatted(date: .abbreviated, time: .shortened))
            }
            if model.trends.isCalculating || model.isUpdatingRecord {
                HStack(spacing: 12) { ProgressView(); Text("Looking for something newer") }
            } else if model.trends.problem != nil, !model.isSampleData {
                Label("Showing the previous result. The latest calculation couldn't finish.", systemImage: "exclamationmark.triangle")
                Button("Try again") { model.trends.invalidate() }
            }
            if model.recordFailed, !model.isSampleData {
                Label("The last update didn't finish. PulseMood tries again the next time you open it.", systemImage: "exclamationmark.triangle")
            }
            if !model.isSampleData, !model.unavailableInRecord.isEmpty { UnavailableTypes() }
        }
    }
}
