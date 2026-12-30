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

    /// From the record, for today and a whole year before it. The screen shows 365 days with today. Stops between steps when the task is cancelled.
    public static func rebuilt(_ history: RecordHistory, now: Date, zone: TimeZone, days: Int = 366) throws -> Trends {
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
        for number in stride(from: today.number, through: max(baselines.days.lowerBound.number, today.number - 364), by: -1) {
            if let day = self[signal, LocalDay(number: number)], day.value != nil { return day }
        }
        return nil
    }

    // MARK: Looking back

    /// What the app could have said about a day when it ended.
    public struct Known: Sendable {
        public var end: DayEnd
        /// Fails if there was no complete record by then.
        public var day: Result<Day, DailyValues.NotReady>
    }

    public static func known(_ history: RecordHistory, _ signal: Signal, on day: LocalDay, now: Date) throws -> Known {
        let end = DayEnd(day, in: history, now: now)
        try Task.checkCancellation()
        let baselines: Baselines
        do { baselines = try Baselines.asKnown(history, days: day...day, at: end.lastMoment) } catch { return Known(end: end, day: .failure(error)) }
        try Task.checkCancellation()
        return Known(end: end, day: .success(Self.day(Assessments(baselines), signal, day)!))
    }
}

/// When a day was over, as far as the record knew at that moment. What arrives later can't move it,
/// and neither can the clock of the iPhone it is looked at with.
public struct DayEnd: Hashable, Sendable {
    /// The last moment before midnight, or now if the day isn't over. All of the record is compared with it in the same way,
    /// so what came at midnight belongs to the next day.
    public let lastMoment: Date
    public let isOver: Bool
    public let timeZoneId: String
    /// Why the end is only a guess. Nil if it isn't.
    public let doubt: Doubt?

    public enum Doubt: Hashable, Sendable {
        /// Nothing in the record said which zone it was by then, and the one at its start isn't certain either.
        case notRecorded
        /// Something that is deleted or can't be read now may have said that it was another zone.
        case lost
    }

    /// The zone of the last record of Apple's that had ended, once it had been read. The same rule as for the values.
    private struct Hint { var known: Date; var end: Date; var zone: String }

    public init(_ day: LocalDay, in history: RecordHistory, now: Date) {
        // Midnight is between these two in every zone. Only what is learned meanwhile can matter.
        let next = Date(timeIntervalSince1970: Double(day.number + 1) * 86_400)
        let first = next.addingTimeInterval(-15 * 3600), last = next.addingTimeInterval(15 * 3600)

        var hints: [Hint] = [], hidden: [Hint] = []
        for entry in history.entries {
            let r = entry.record, known = max(entry.firstObservedAt, r.end)
            guard known <= last, r.source.bundleId.hasPrefix("com.apple."), RecordHistory.used.contains(r.metric),
                  let zone = r.timeZoneId, TimeZone(identifier: zone) != nil else { continue }
            let hint = Hint(known: known, end: r.end, zone: zone)
            if history.isUsable(r) { hints.append(hint) } else { hidden.append(hint) }
        }
        hints.sort { $0.known < $1.known }
        func find(_ hints: [Hint]) -> (end: Date, zone: String, isRecorded: Bool) { Self.find(day, hints, history, from: first, to: last) }
        let found = find(hints)
        isOver = found.end <= now
        lastMoment = isOver ? found.end.justBefore : now
        timeZoneId = found.zone

        /// What can't be read now is still there, so it can be tried. It only says how sure the end is.
        func isHiddenMissed() -> Bool {
            !hidden.isEmpty && find((hints + hidden).sorted { $0.known < $1.known }).end != found.end
        }
        doubt = !found.isRecorded ? .notRecorded
            : Self.mayMissDeleted(history.tombstones, hints, from: first, to: lastMoment) || isHiddenMissed() ? .lost : nil
    }

    private static func find(_ day: LocalDay, _ hints: [Hint], _ history: RecordHistory, from first: Date, to last: Date)
        -> (end: Date, zone: String, isRecorded: Bool) {
        let notes = history.settings.filter { $0.name == .timeZone }.map(\.date)
        let moments = Set([first] + (hints.map(\.known) + notes).filter { $0 > first && $0 <= last }).sorted()
        var i = 0, best: Hint?, out = (end: last, zone: "UTC", isRecorded: false)
        for (n, moment) in moments.enumerated() {
            while i < hints.count, hints[i].known <= moment {
                if best.map({ ($0.end, $0.zone) < (hints[i].end, hints[i].zone) }) ?? true { best = hints[i] }
                i += 1
            }
            let start = StartingZone(startedAt: history.info.startedAt, log: history.settings.filter { $0.date <= moment })
            let id = best?.zone ?? start.identifier
            let midnight = midnight(after: day, in: TimeZone(identifier: id) ?? .gmt)
            // A trip or a late reading may show that the day is already over.
            if midnight > moment || n == 0 { (out.zone, out.isRecorded) = (id, best != nil || start.isCertain) }
            out.end = max(moment, midnight)
            // What comes at midnight is too late to count.
            if n + 1 == moments.count || out.end <= moments[n + 1] { break }
        }
        return out
    }

    /// Nothing is kept of a deleted reading but its type, its day and when it was here. So it may have named any zone,
    /// unless it was gone before the day could end anywhere, came too late, or a newer reading had the last word.
    private static func mayMissDeleted(_ marks: [SampleLedger.Tombstone], _ hints: [Hint], from first: Date, to lastMoment: Date) -> Bool {
        var newest: [Date] = []
        for hint in hints { newest.append(max(hint.end, newest.last ?? .distantPast)) }
        return marks.contains { mark in
            guard RecordHistory.used.contains(mark.metric), mark.deletedAt > first, mark.firstObservedAt <= lastMoment else { return false }
            // It ended before it was read, and within a day of its start.
            let end = min(mark.firstObservedAt, Date(timeIntervalSince1970: Double(mark.day.number + 2) * 86_400 + 12 * 3600))
            let i = hints.partitionIndex { $0.known > max(first, mark.firstObservedAt) }
            return i == 0 || newest[i - 1] <= end
        }
    }

    /// The first moment of the next day. Days with a clock change are shorter or longer.
    static func midnight(after day: LocalDay, in zone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        // Midday exists on every day. Midnight doesn't, where the clock changes then.
        let utc = Date(timeIntervalSince1970: Double(day.number) * 86_400 + 43_200)
        let noon = utc.addingTimeInterval(-Double(zone.secondsFromGMT(for: utc)))
        return calendar.dateInterval(of: .day, for: noon)!.end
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

    /// When a value may need other words: the next noon or midnight.
    public static func nextChange(after now: Date, in zone: TimeZone) -> Date {
        let midnight = DayEnd.midnight(after: LocalDay(now, in: zone), in: zone)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: now) ?? midnight
        return noon > now ? min(noon, midnight) : midnight
    }
}
