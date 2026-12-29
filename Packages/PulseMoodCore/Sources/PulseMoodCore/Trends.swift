import Foundation

/// Everything the Trends screen shows, from one calculation. Kept in memory only, never stored.
/// Display rules: docs/algorithms/trends-screen.md.
public struct Trends: Sendable {
    public let assessments: Assessments
    /// By day.
    public let changes: [GradualChange]
    /// The day this was calculated on, by the clock of the iPhone.
    public let today: LocalDay
    public var baselines: Baselines { assessments.baselines }

    /// From the record, for the days up to today. Stops between steps when the task is cancelled.
    public static func rebuilt(_ history: RecordHistory, now: Date, zone: TimeZone, days: Int = 365) throws -> Trends {
        let today = LocalDay(now, in: zone)
        let baselines = try Baselines.rebuilt(history, days: today.advanced(by: 1 - days)...today, now: now)
        try Task.checkCancellation()
        let assessments = Assessments(baselines)
        try Task.checkCancellation()
        return Trends(assessments, GradualChanges(baselines).notes, today: today)
    }

    init(_ assessments: Assessments, _ changes: [GradualChange], today: LocalDay) {
        (self.assessments, self.changes, self.today) = (assessments, changes, today)
    }

    // MARK: One day

    public struct Day: Hashable, Sendable, Identifiable {
        public var baseline: Baseline
        public var quality: Assessment
        public var confidence: Assessment
        public var id: LocalDay { baseline.day }
        public var value: Double? { baseline.observation.value }
        public var standing: Standing { Standing(baseline, quality: quality, confidence: confidence) }
    }

    public subscript(_ signal: Signal, _ day: LocalDay) -> Day? { Self.day(assessments, signal, day) }

    private static func day(_ a: Assessments, _ signal: Signal, _ day: LocalDay) -> Day? {
        guard let judged = a[signal, day], let baseline = a.baselines[signal, day] else { return nil }
        return Day(baseline: baseline, quality: judged.quality, confidence: judged.confidence)
    }

    /// The last days up to today, oldest first. Fewer days are always a part of more days.
    public func days(_ signal: Signal, last count: Int) -> [Day] {
        (0..<count).reversed().compactMap { self[signal, today.advanced(by: -$0)] }
    }

    /// Changes noted in the last days, newest first.
    public func changes(_ signal: Signal, last count: Int) -> [GradualChange] {
        changes.reversed().filter { $0.signal == signal && $0.day > today.advanced(by: -count) && $0.day <= today }
    }

    // MARK: The newest value

    /// The newest day with a value, however old. How old is up to `Recency`.
    public func newest(_ signal: Signal) -> Day? {
        for number in stride(from: today.number, through: baselines.days.lowerBound.number, by: -1) {
            if let day = self[signal, LocalDay(number: number)], day.value != nil { return day }
        }
        return nil
    }

    // MARK: Looking back

    /// The end of a day on the clock of that place, or now if it isn't over. Days with a clock change are shorter or longer.
    public static func cutoff(_ day: LocalDay, in zone: TimeZone, now: Date) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        // Midday exists on every day. Midnight doesn't, where the clock changes then.
        let utc = Date(timeIntervalSince1970: Double(day.number) * 86_400 + 43_200)
        let noon = utc.addingTimeInterval(-Double(zone.secondsFromGMT(for: utc)))
        return min(now, calendar.dateInterval(of: .day, for: noon)!.end)
    }

    /// What the app could have said about a day when it ended. Throws `DailyValues.NotReady` if it had no complete record by then.
    public static func known(_ history: RecordHistory, _ signal: Signal, on day: LocalDay, in zone: TimeZone, now: Date) throws -> Day {
        let baselines = try Baselines.asKnown(history, days: day...day, at: cutoff(day, in: zone, now: now))
        try Task.checkCancellation()
        return Self.day(Assessments(baselines), signal, day)!
    }
}

/// How a day compares with the 30 days before it, in words. The two limits only choose the words. They say nothing about health.
public enum Standing: Hashable, Sendable {
    case higher, lower, usual
    /// There is a comparison, but it isn't reliable enough for words.
    case notReliable
    /// Why there is none.
    case unavailable([BaselineReason])
    /// Regularity is never ranked: neighbouring values share 13 of their 14 nights.
    case notCompared

    static let limits = (low: 20.0, high: 80.0)

    init(_ b: Baseline, quality: Assessment, confidence: Assessment) {
        guard let comparison = b.comparison else { self = .notCompared; return }
        guard let rank = comparison.percentile.value, let z = comparison.zScore.value else {
            self = .unavailable(comparison.percentile.reasons)
            return
        }
        func isReliable(_ a: Assessment) -> Bool { a.level == .high || a.level == .medium }
        guard isReliable(quality), isReliable(confidence) else { self = .notReliable; return }
        // The rank counts equal values too, so a value like the median could seem high. The sign of z settles it.
        self = rank >= Self.limits.high && z > 0 ? .higher : rank <= Self.limits.low && z < 0 ? .lower : .usual
    }
}

/// How old a value is. An old night is never shown as today's.
public enum Recency: Hashable, Sendable {
    case today
    /// Apple may still change it.
    case todayMayChange
    /// Yesterday's night, until noon.
    case latestNight
    case past

    public init(_ signal: Signal, _ day: LocalDay, now: Date, zone: TimeZone) {
        let today = LocalDay(now, in: zone)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        if day >= today {
            self = signal == .restingHeartRate ? .todayMayChange : .today
        } else if signal != .restingHeartRate, day == today.advanced(by: -1), calendar.component(.hour, from: now) < 12 {
            self = .latestNight
        } else {
            self = .past
        }
    }
}
