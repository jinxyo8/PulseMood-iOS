import Foundation

/// Provisional, like every number here, until checked against real data.
public struct BaselineParameters: Hashable, Sendable {
    public var daily = DailyParameters()
    /// Valid values needed in the last 7, 30 and 90 days.
    public var minWeek = 4
    public var minMonth = 14
    public var minQuarter = 30
    public var minLowMark = 60
    public var comparisonTier = MaturityTier.l2
    public var lowMarkTier = MaturityTier.l4
    /// Below these, a spread says nothing. They are never used in its place.
    public var minHeartRateSpread = 0.5
    public var minSleepSpread = 5.0

    public init() {}

    /// A window can't need more values than it has days, and an empty one has no median.
    var isValid: Bool {
        1...7 ~= minWeek && 1...30 ~= minMonth && 1...90 ~= minQuarter && 1...90 ~= minLowMark
            && minHeartRateSpread > 0 && minSleepSpread > 0
    }

    /// Nil when the values hardly differ. HRV values are logarithms.
    func spread(_ x: [Double], _ signal: Signal) -> RobustScale? {
        switch signal {
        case .overnightHRV: RobustScale(x, fallback: daily.audit.dispersionFallback)
        case .sleepingHeartRate, .restingHeartRate: RobustScale(x, minimum: minHeartRateSpread)
        case .sleepDuration, .sleepRegularity: RobustScale(x, minimum: minSleepSpread)
        }
    }
}

public enum BaselineReason: String, CaseIterable, Sendable {
    /// Too few values so far.
    case insufficientBaseline = "insufficient_baseline"
    /// Enough values once, but too few in this window.
    case sparseWindow = "sparse_window"
    /// The values hardly differ. HRV has a rule of its own, in ADR-0002.
    case lowDispersion = "low_dispersion"
    case zeroDispersion = "zero_dispersion"
    /// The day itself has no value. Why is in `DailyValue.missing`.
    case noValue = "no_value"
    /// The day's value may have been different: something it depends on is gone.
    case incompleteReplay = "incomplete_replay"
}

/// A number, or every reason there is none.
public enum Estimate: Hashable, Sendable {
    case value(Double)
    case unavailable([BaselineReason])

    public var value: Double? { if case .value(let x) = self { x } else { nil } }
    public var reasons: [BaselineReason] { if case .unavailable(let r) = self { r } else { [] } }
}

/// What is usual for one signal before a day, and how that day compares.
/// The two are apart: a missing day keeps its baseline, and a short history keeps the day's value.
public struct Baseline: Hashable, Sendable {
    public var observation: DailyValue
    public var maturity: Maturity
    public var week: Reference
    public var month: Reference
    public var quarter: Reference
    /// Nil for regularity: neighbouring values share 13 of their 14 nights, so they say little about spread.
    public var comparison: Comparison?
    /// The 5th percentile of the last 90 days, in the unit of the signal. Not the rank of this day.
    public var lowMark: Estimate?

    public var signal: Signal { observation.signal }
    public var day: LocalDay { observation.day }

    public struct Maturity: Hashable, Sendable {
        public var tier: MaturityTier
        /// Valid values before this day, ever and in the last 90 days.
        public var total: Int
        public var recent: Int
    }

    /// The days before this one. It never holds the day itself.
    public struct Reference: Hashable, Sendable {
        public var days: ClosedRange<LocalDay>
        public var used: Int
        /// Days without a value.
        public var missing: Int
        /// Values marked `incomplete_replay`. What was known then leaves them out, rebuilt history uses them.
        public var incomplete: Int
        /// Days without a value that may have had one: something they depend on is gone. Part of `missing`.
        public var lost: Int
        public var sources: [String]
        /// Main watches and time zones of the used values, in order. The same one again after a change is a new entry.
        public var watches: [String]
        public var timeZones: [String]
        public var uncertainTimeZones: Int
        public var ambiguousWatches: Int
        public var median: Estimate
    }

    /// The day against the last 30 days.
    public struct Comparison: Hashable, Sendable {
        /// For HRV, on the scale of its natural logarithm.
        public var zScore: Estimate
        /// Share of the last 30 days at or below this one, 0 to 100.
        public var percentile: Estimate
        /// Nil when there are too few values or they hardly differ.
        public var spread: RobustScale?
    }
}

/// Baselines for each day and signal, from daily values. Calculated every time and never stored.
/// Rules: docs/algorithms/baselines-and-trends.md.
public struct Baselines: Hashable, Sendable {
    /// The values everything here was made from, with the mode, the moment and the versions of the rules.
    public let daily: DailyValues
    public let parameters: BaselineParameters
    public let days: ClosedRange<LocalDay>
    /// By day, then in the order of `Signal.allCases`.
    public let values: [Baseline]

    public subscript(_ signal: Signal, _ day: LocalDay) -> Baseline? {
        days.contains(day) ? values[(day.number - days.lowerBound.number) * Signal.allCases.count + signal.position] : nil
    }

    /// What the record says now about past days.
    public static func rebuilt(_ history: RecordHistory, days: ClosedRange<LocalDay>, now: Date,
                               parameters: BaselineParameters = .init()) throws(DailyValues.NotReady) -> Baselines {
        .init(try .rebuilt(history, days: reach(history, days), now: now, parameters: parameters.daily), days, parameters)
    }

    /// What the app could have said at `time`.
    public static func asKnown(_ history: RecordHistory, days: ClosedRange<LocalDay>, at time: Date,
                               parameters: BaselineParameters = .init()) throws(DailyValues.NotReady) -> Baselines {
        .init(try .asKnown(history, days: reach(history, days), at: time, parameters: parameters.daily), days, parameters)
    }

    /// From the first record on, because maturity counts every value there ever was.
    private static func reach(_ history: RecordHistory, _ days: ClosedRange<LocalDay>) -> ClosedRange<LocalDay> {
        let window = days.lowerBound.advanced(by: -90)
        guard let first = history.entries.map(\.record.end).min() else { return window...days.upperBound }
        // A day early, whatever the zone.
        return min(window, LocalDay(number: Int((first.timeIntervalSince1970 / 86_400).rounded(.down)) - 1))...days.upperBound
    }

    /// `daily` must reach back 90 days before the first day.
    init(_ daily: DailyValues, _ days: ClosedRange<LocalDay>, _ parameters: BaselineParameters) {
        precondition(parameters.isValid)
        self.daily = daily
        self.days = days
        self.parameters = parameters
        let count = Signal.allCases.count, start = daily.values[0].day.number
        // Per signal, one value for every day from the first on.
        let series = Signal.allCases.map { signal in
            stride(from: signal.position, to: daily.values.count, by: count).map { daily.values[$0] }
        }
        // What counts so far, so that no day has to look at the whole history.
        let totals = series.map { values in
            values.reduce(into: [0]) { $0.append($0.last! + (Self.isValid($1, daily.mode) ? 1 : 0)) }
        }
        values = (days.lowerBound.number...days.upperBound.number).flatMap { number in
            zip(series, totals).map { Self.baseline($0, at: number - start, total: $1[number - start], daily.mode, parameters) }
        }
    }

    /// The values of the days before `day` that count towards its baseline.
    func reference(_ signal: Signal, before day: LocalDay, days count: Int) -> [DailyValue] {
        (1...count).reversed().compactMap { daily[signal, day.advanced(by: -$0)] }.filter { Self.isValid($0, daily.mode) }
    }

    /// Every day from the first on. Nil where a value may not count.
    func series(_ signal: Signal) -> [DailyValue?] {
        stride(from: signal.position, to: daily.values.count, by: Signal.allCases.count)
            .map { Self.isValid(daily.values[$0], daily.mode) ? daily.values[$0] : nil }
    }

    /// The nights these regularity values were really made of, each once and in order.
    func nights(behind days: [LocalDay]) -> [DailyValue] {
        let window = parameters.daily.regularityNights
        let all = Set(days.flatMap { day in (0..<window).map { day.advanced(by: -$0) } })
        return all.sorted().compactMap { daily[.sleepDuration, $0] }.filter { $0.value != nil }
    }

    /// Whether a value may count towards a baseline.
    private static func isValid(_ v: DailyValue, _ mode: DailyValues.Mode) -> Bool {
        v.value != nil && !(mode == .asKnown && v.isIncomplete)
    }

    private static func baseline(_ all: [DailyValue], at i: Int, total: Int, _ mode: DailyValues.Mode,
                                 _ p: BaselineParameters) -> Baseline {
        let target = all[i], signal = target.signal, isLog = signal == .overnightHRV
        func numbers(_ values: [DailyValue]) -> [Double] { values.compactMap(\.value).map { isLog ? log($0) : $0 } }
        func inUnit(_ x: Double) -> Double { isLog ? exp(x) : x }
        /// Nil when there are enough.
        func shortage(_ count: Int, _ minimum: Int) -> BaselineReason? {
            count >= minimum ? nil : total < minimum ? .insufficientBaseline : .sparseWindow
        }
        func reference(_ length: Int, _ minimum: Int) -> (Baseline.Reference, [Double]) {
            let window = all[(i - length)..<i], used = window.filter { isValid($0, mode) }, x = numbers(used)
            let median = shortage(used.count, minimum).map { Estimate.unavailable([$0]) } ?? .value(inUnit(Stats.median(x)!))
            return (.init(days: window.first!.day...window.last!.day, used: used.count,
                          missing: window.count { $0.value == nil }, incomplete: window.count { $0.value != nil && $0.isIncomplete },
                          lost: window.count { $0.value == nil && $0.isIncomplete },
                          sources: Set(used.flatMap(\.sources)).sorted(),
                          watches: changes(used.compactMap(\.watch.inUse)), timeZones: changes(used.map(\.timeZoneId)),
                          uncertainTimeZones: used.count { !$0.isTimeZoneCertain },
                          ambiguousWatches: used.count { $0.watch.isAmbiguous }, median: median), x)
        }
        let (week, _) = reference(7, p.minWeek), (month, monthly) = reference(30, p.minMonth)
        let (quarter, quarterly) = reference(90, p.minQuarter)
        let maturity = Baseline.Maturity(tier: .overnight(cumulativeNights: total, nightsInLast90Days: quarter.used),
                                         total: total, recent: quarter.used)
        var out = Baseline(observation: target, maturity: maturity, week: week, month: month, quarter: quarter)
        guard signal != .sleepRegularity else { return out }

        // Counts and tiers agree with the numbers used today. The tier is checked too, in case either changes.
        if let reason = shortage(quarter.used, p.minLowMark) ?? (maturity.tier < p.lowMarkTier ? .insufficientBaseline : nil) {
            out.lowMark = .unavailable([reason])
        } else {
            out.lowMark = .value(inUnit(Stats.quantile(quarterly, 0.05)!))
        }

        var reasons: [BaselineReason] = [], spread: RobustScale?
        if let reason = shortage(month.used, p.minMonth) ?? (maturity.tier < p.comparisonTier ? .insufficientBaseline : nil) {
            reasons.append(reason)
        } else {
            spread = p.spread(monthly, signal)
            if spread == nil { reasons.append(isLog ? .zeroDispersion : .lowDispersion) }
        }
        if target.value == nil { reasons.append(.noValue) }
        else if !isValid(target, mode) { reasons.append(.incompleteReplay) }
        if reasons.isEmpty, let spread, let x = numbers([target]).first {
            out.comparison = .init(zScore: .value(spread.z(x)), percentile: .value(Stats.percentileRank(of: x, in: monthly)!), spread: spread)
        } else {
            out.comparison = .init(zScore: .unavailable(reasons), percentile: .unavailable(reasons), spread: spread)
        }
        return out
    }

    /// Without neighbours that are the same.
    private static func changes(_ x: [String]) -> [String] {
        x.reduce(into: []) { if $0.last != $1 { $0.append($1) } }
    }
}
