import Charts
import PulseMoodCore
import SwiftUI

extension TrendTexts {
    static var app: TrendTexts { TrendTexts(.app, locale: .current) }
}

extension Color {
    /// For explanations: a little stronger than secondary, which is hard to read in small text.
    static let explanation = Color.primary.opacity(0.75)
}

/// A day of one signal, for navigation.
struct TrendDay: Hashable { var signal: Signal; var day: LocalDay }

/// Five signals, each with its newest value and how it compares. Rules: docs/algorithms/trends-screen.md.
struct TrendsView: View {
    @Environment(AuditModel.self) private var model
    @State private var path = TrendsView.startPath
    /// Moves on at noon and at midnight, when words like "Last night" stop being true.
    @State private var clock = Date.now

    var body: some View {
        NavigationStack(path: $path) {
            List {
                TrendsNotice()
                if let trends = model.trends.trends {
                    ForEach(Signal.allCases, id: \.self) { signal in
                        Section {
                            NavigationLink(value: signal) { SignalRow(signal: signal, trends: trends, now: clock) }
                                .accessibilityIdentifier(signal.rawValue)
                        }
                    }
                }
            }
            .navigationTitle("Trends")
            .navigationDestination(for: Signal.self) { SignalView(signal: $0) }
            .navigationDestination(for: TrendDay.self) { DayView(signal: $0.signal, day: $0.day) }
        }
        .modifier(KeepsTrends(clock: $clock))
    }

    /// For the screenshot step: `-trend restingHeartRate`, and `-trendDay 3` for the page of three days ago.
    private static var startPath: NavigationPath {
        var path = NavigationPath()
        #if DEBUG
        let settings = UserDefaults.standard
        if let signal = settings.string(forKey: "trend").flatMap(Signal.init(rawValue:)) {
            path.append(signal)
            if settings.object(forKey: "trendDay") != nil {
                path.append(TrendDay(signal: signal, day: LocalDay(.now, in: .current).advanced(by: -settings.integer(forKey: "trendDay"))))
            }
        }
        #endif
        return path
    }
}

/// Calculates the trends whenever they are out of date, and moves the clock on at noon and midnight. For every screen made from them.
struct KeepsTrends: ViewModifier {
    @Environment(AuditModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Binding var clock: Date

    func body(content: Content) -> some View {
        content
            .task(id: model.trends.revision) { await model.updateTrends() }
            .task(id: [clock.timeIntervalSince1970, Double(model.today.snapshot?.number ?? 0)]) {
                // Goes on counting while the app is away, so it is never late by more than a moment.
                let wait = model.today.nextChange(after: clock, zone: .current).timeIntervalSinceNow
                guard (try? await Task.sleep(for: .seconds(max(wait, 1)))) != nil else { return }
                tick()
            }
            // Also when the user changes the clock or the time zone.
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in tick() }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                clock = .now
                model.refreshToday()
            }
    }

    private func tick() {
        clock = .now
        model.dayMayHaveChanged()
        model.refreshToday()
    }
}

/// On every page: that this is provisional, and why there are no results if there are none.
struct TrendsNotice: View {
    @Environment(AuditModel.self) private var model

    var body: some View {
        Section {
            Label(TrendTexts.app.notice, systemImage: "info.circle").font(.footnote)
            if model.isSampleData { SampleNote() }
            if model.isDeletionPending {
                Label("The saved data is being deleted.", systemImage: "trash")
            } else if model.trends.trends == nil, let problem = model.trends.problem {
                let words = TrendTexts.app.problem(problem)
                VStack(alignment: .leading, spacing: 4) {
                    Text(words.title).font(.headline)
                    Text(words.text).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            } else if model.trends.trends == nil || model.trends.isCalculating {
                HStack(spacing: 12) { ProgressView(); Text("Calculating trends") }
            }
            if !model.isSampleData, !model.unavailableInRecord.isEmpty {
                UnavailableTypes()
            }
        }
    }
}

private struct SignalRow: View {
    @Environment(\.dynamicTypeSize) private var size
    let signal: Signal
    let trends: Trends
    let now: Date

    var body: some View {
        let words = TrendTexts.app
        VStack(alignment: .leading, spacing: 6) {
            if let newest = trends.newest(signal), let value = newest.value {
                let recency = Recency(signal, newest.baseline.day, now: now, zone: .current)
                // Below each other with large text, so that neither is cut off.
                if size.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 2) { title; number(value) }
                } else {
                    HStack(alignment: .firstTextBaseline) { title; Spacer(minLength: 12); number(value) }
                }
                Text(words.recency(recency, newest))
                    .font(recency == .past ? .subheadline.weight(.semibold) : .subheadline)
                if let missing = words.missingNow(signal, recency, today: trends[signal, trends.today]) {
                    Text(missing).font(.footnote).foregroundStyle(.secondary)
                }
                if signal != .sleepRegularity { Text(words.standing(newest.standing, newest)) }
                Text(words.usual(newest.baseline)).font(.footnote).foregroundStyle(Color.explanation)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Data quality: \(words.level(newest.quality.level))")
                    Text("Confidence: \(words.level(newest.confidence.level))")
                }
                .font(.footnote).foregroundStyle(Color.explanation)
            } else {
                title
                if let today = trends[signal, trends.today] { Text(words.noValue(today.baseline.observation)) }
                Text("No value in the last 365 days.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        // As tall as its text needs. Otherwise the list can cut off a name that wraps, with large text.
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private var title: some View { Text(TrendTexts.app.name(signal)).font(.headline) }
    private func number(_ value: Double) -> some View {
        Text(TrendTexts.app.value(value, signal)).font(.title3).monospacedDigit().fixedSize()
    }
}

// MARK: One signal

private struct SignalView: View {
    @Environment(AuditModel.self) private var model
    let signal: Signal
    @State private var length = SignalView.startLength

    var body: some View {
        let words = TrendTexts.app
        List {
            TrendsNotice()
            if let trends = model.trends.trends {
                let days = trends.days(signal, last: length)
                Section {
                    Text(words.about(signal))
                    Picker("Period", selection: $length) {
                        ForEach([30, 90, 365], id: \.self) { Text("\($0) days").tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if days.contains(where: { $0.value != nil }) {
                        TrendChart(signal: signal, days: days, today: trends.today)
                    } else {
                        Text("No value in this period.").foregroundStyle(.secondary)
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Each dot is a day, and a hollow one has low data quality. The line is what was usual: the median of the 30 days before. Gaps are days without a value.")
                        Text(words.rebuiltNote)
                    }
                    .foregroundStyle(Color.explanation)
                }
                if signal != .sleepRegularity {
                    Section("Gradual change") {
                        let changes = trends.changes(signal, last: length)
                        ForEach(changes, id: \.self) { change in
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(words.change(change), id: \.self) { Text($0) }
                            }
                            .accessibilityElement(children: .combine)
                        }
                        if changes.isEmpty {
                            Text("Nothing was noted in this period. Small or slow changes can go unnoticed.").foregroundStyle(.secondary)
                        }
                    }
                }
                Section("Days") {
                    ForEach(days.reversed()) { day in
                        NavigationLink(value: TrendDay(signal: signal, day: day.baseline.day)) {
                            LabeledContent(words.date(day.baseline.day)) {
                                if let value = day.value {
                                    Text(words.value(value, signal)).monospacedDigit()
                                } else {
                                    Text("No value")
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(words.name(signal))
        .navigationBarTitleDisplayMode(.inline)
    }

    private static var startLength: Int {
        #if DEBUG
        let days = UserDefaults.standard.integer(forKey: "trendLength")
        if days > 0 { return days }
        #endif
        return 30
    }
}

private struct TrendChart: View {
    let signal: Signal
    let days: [Trends.Day]
    let today: LocalDay

    /// A stretch of days whose usual value is known, so that the line stops where it isn't.
    private struct Usual: Identifiable { var id: Int; var stretch: Int; var value: Double }

    private var line: [Usual] {
        var out: [Usual] = [], stretch = 0
        for day in days {
            guard let value = day.baseline.month.median.value else { stretch += 1; continue }
            out.append(Usual(id: day.baseline.day.number, stretch: stretch, value: value))
        }
        return out
    }

    var body: some View {
        let words = TrendTexts.app, first = days.first?.baseline.day.number ?? today.number
        let size: CGFloat = days.count > 100 ? 12 : 36
        Chart {
            ForEach(line) { x in
                LineMark(x: .value("Day", x.id), y: .value("Usual", x.value), series: .value("Stretch", x.stretch))
                    .foregroundStyle(.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .accessibilityHidden(true)
            }
            ForEach(days) { day in
                if let value = day.value {
                    PointMark(x: .value("Day", day.baseline.day.number), y: .value("Value", value))
                        .symbol(day.quality.level == .low ? AnyChartSymbolShape(BasicChartSymbolShape.circle.strokeBorder(lineWidth: 1.5))
                            : AnyChartSymbolShape(BasicChartSymbolShape.circle))
                        .symbolSize(size)
                        .foregroundStyle(.tint)
                        .accessibilityLabel(words.date(day.baseline.day))
                        .accessibilityValue(words.value(value, signal))
                }
            }
        }
        .chartLegend(.hidden)
        .chartXScale(domain: (first - 1)...(today.number + 1))
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxis {
            AxisMarks(values: ticks(from: first)) { mark in
                AxisGridLine()
                AxisValueLabel(anchor: .top) {
                    if let number = mark.as(Int.self) { Text(words.shortDate(LocalDay(number: number))) }
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: levels) { mark in
                AxisGridLine()
                AxisValueLabel {
                    if let value = mark.as(Double.self) { Text(words.axis(value, signal)) }
                }
            }
        }
        // Larger labels would leave no room for the chart. Every value is in the list of days as well.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(height: 220)
        .padding(.vertical, 8)
        .accessibilityIdentifier("trendChart")
    }

    /// Sleep has lines at whole hours, which are easier to read than 8 h 20 min.
    private var levels: AxisMarkValues {
        guard signal == .sleepDuration else { return .automatic }
        let values = days.compactMap(\.value), range = (values.max() ?? 0) - (values.min() ?? 0)
        return .stride(by: range > 5 * 60 ? 120.0 : 60.0)
    }

    /// Four dates, with room for the first and the last one.
    private func ticks(from first: Int) -> [Int] {
        let step = max(1, (today.number - first) / 4)
        return (0..<4).map { first + step / 2 + $0 * step }
    }
}

// MARK: One day

struct DayView: View {
    @Environment(AuditModel.self) private var model
    let signal: Signal
    let day: LocalDay
    @State private var showsKnown = false
    @State private var known: Known?

    /// Belongs to one state of the record. Anything older isn't shown.
    private struct Known { var revision: Int; var result: Result<Trends.Known, any Error> }
    private struct Request: Hashable { var isKnown: Bool; var revision: Int; var attempt: Int }

    private var current: Known? { known?.revision == model.trends.revision ? known : nil }
    private var end: DayEnd? { showsKnown ? try? current?.result.get().end : nil }

    var body: some View {
        let words = TrendTexts.app
        List {
            TrendsNotice()
            if let trends = model.trends.trends {
                Section {
                    Picker("Made from", selection: $showsKnown) {
                        Text("Today's data").tag(false)
                        Text("Known that day").tag(true)
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(showsKnown ? words.knownNote(day, isToday: end.map { !$0.isOver } ?? (day == trends.today)) : words.rebuiltNote)
                        if let end, let guess = words.uncertainEnd(end) { Text(guess) }
                    }
                    .foregroundStyle(Color.explanation)
                }
                if !showsKnown {
                    if let result = trends[signal, day] { DayResults(day: result) }
                } else if let current {
                    switch current.result.map(\.day) {
                    case .success(.success(let result)): DayResults(day: result)
                    case .success(.failure), .failure(is DailyValues.NotReady): Text(words.notKnown)
                    case .failure: Text(words.problem(.failed).title)
                    }
                } else {
                    HStack(spacing: 12) { ProgressView(); Text("Calculating trends") }
                }
            }
        }
        .navigationTitle(words.date(day))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: Request(isKnown: showsKnown, revision: model.trends.revision, attempt: model.trends.attempt)) { await look() }
    }

    private func look() async {
        let revision = model.trends.revision
        guard showsKnown, known?.revision != revision, let result = await model.knownDay(signal, day),
              !Task.isCancelled, revision == model.trends.revision else { return }
        known = Known(revision: revision, result: result)
    }
}

private struct DayResults: View {
    let day: Trends.Day

    var body: some View {
        let words = TrendTexts.app, b = day.baseline, signal = b.signal, v = b.observation
        Section(words.name(signal)) {
            if v.isIncomplete {
                Label(words.incomplete, systemImage: "exclamationmark.triangle")
            }
            if let value = day.value {
                LabeledContent("Value") { Text(words.value(value, signal)).monospacedDigit() }
                Text(words.standing(day.standing, day))
            } else {
                Text(words.noValue(v))
            }
        }
        Section {
            ForEach([b.week, b.month, b.quarter], id: \.days) { reference in
                LabeledContent {
                    Text(reference.median.value.map { words.value($0, signal) } ?? words.level(.unknown)).monospacedDigit()
                } label: {
                    Text("Median of \(reference.days.upperBound.number - reference.days.lowerBound.number + 1) days")
                    Text(words.coverage(reference))
                }
            }
        } header: {
            Text("Before this day")
        } footer: {
            Text("The day itself is never part of these.")
        }
        reasons("Data quality: \(words.level(day.quality.level))", day.quality, .value)
        reasons("Confidence: \(words.level(day.confidence.level))", day.confidence, .comparison)
        Section {
            DisclosureGroup("Technical details") {
                if signal == .sleepRegularity {
                    LabeledContent("Nights used", value: "\(v.used)")
                } else {
                    LabeledContent("Records used", value: "\(v.used)")
                    LabeledContent("Left out", value: "\(v.excluded)")
                }
                list("Sources", v.sources.map(words.device))
                list("Main watch", v.watch.inUse.map { [words.device($0)] } ?? [])
                list("Main watches in the last 30 days", b.month.watches.map(words.device))
                LabeledContent("Time zone", value: v.timeZoneId)
                LabeledContent("Maturity") { Text(words.maturity(b.maturity)) }
                if let low = b.lowMark?.value { LabeledContent("5th percentile of 90 days", value: words.value(low, signal)) }
                LabeledContent("Rules", value: DailyParameters().parameterVersion)
            }
        }
    }

    @ViewBuilder private func list(_ title: LocalizedStringKey, _ items: [String]) -> some View {
        if !items.isEmpty { LabeledContent(title, value: items.joined(separator: ", ")) }
    }

    private func reasons(_ title: LocalizedStringKey, _ a: Assessment, _ subject: TrendTexts.Subject) -> some View {
        Section(title) {
            ForEach(a.findings, id: \.self) { Text(TrendTexts.app.reason($0.reason, day, subject)) }
            if a.findings.isEmpty { Text("Nothing was found that would lower it.").foregroundStyle(.secondary) }
        }
    }
}
