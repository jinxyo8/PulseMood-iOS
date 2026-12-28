import Foundation

/// One continuous stretch of sleep, possibly with short awakenings.
public struct SleepSession: Hashable, Sendable {
    public var onset: Date
    public var wake: Date
    /// Canonical date: the local date of waking up.
    public var wakeDate: LocalDay
    public var asleep: IntervalSet
    /// Core, deep and REM only.
    public var confirmedStages: IntervalSet

    public var asleepHours: Double { asleep.duration / 3600 }
}

public struct SleepTimeline: Sendable {
    /// At most one main sleep per wake date, in order.
    public let main: [SleepSession]
    /// Naps and anything else that is not a main sleep.
    public let other: [SleepSession]
    /// Sleeps long enough to be a night but ending outside 03:00–15:00, which the
    /// rules do not map to a wake date. Reported so a shifted schedule is visible.
    public let longSleepsOutsideWakeWindow: Int

    private let otherAsleep: IntervalSet

    public init(segments: [SleepSegment], zones: ZoneTimeline, parameters: AuditParameters) {
        var clusters: [[SleepSegment]] = []
        var clusterEnd = Date.distantPast
        for s in segments where s.stage.isAsleep && s.end > s.start {
            if s.start.timeIntervalSince(clusterEnd) <= parameters.sleepMergeGapMinutes * 60, !clusters.isEmpty {
                clusters[clusters.count - 1].append(s)
                clusterEnd = max(clusterEnd, s.end)
            } else {
                clusters.append([s])
                clusterEnd = s.end
            }
        }
        var best: [LocalDay: SleepSession] = [:], rest: [SleepSession] = [], outside = 0
        for c in clusters {
            let asleep = IntervalSet(c.map { .init($0.start, $0.end) })
            let session = SleepSession(
                onset: asleep.spans[0].start, wake: asleep.spans.last!.end,
                wakeDate: zones.day(asleep.spans.last!.end), asleep: asleep,
                confirmedStages: IntervalSet(c.filter { $0.stage.isConfirmedStage }.map { .init($0.start, $0.end) }))
            let hour = zones.clockHour(session.wake)
            guard session.asleepHours >= parameters.minMainSleepHours else { rest.append(session); continue }
            guard hour >= 3, hour <= 15 else { outside += 1; rest.append(session); continue }
            if let current = best[session.wakeDate] {
                if session.asleep.duration > current.asleep.duration {
                    best[session.wakeDate] = session
                    rest.append(current)
                } else {
                    rest.append(session)
                }
            } else {
                best[session.wakeDate] = session
            }
        }
        main = best.values.sorted { $0.onset < $1.onset }
        other = rest.sorted { $0.onset < $1.onset }
        longSleepsOutsideWakeWindow = outside
        otherAsleep = rest.reduce(IntervalSet()) { $0.union($1.asleep) }
    }

    public struct Position: Sendable {
        public var isInMainSleep: Bool
        public var isNapping: Bool
        /// Wake date of the night (or of the waking day) this moment belongs to.
        public var day: LocalDay
        public var sinceWake: TimeInterval?
        public var sinceOnset: TimeInterval
    }

    /// Where a moment falls relative to the user's own sleep. Nil when no main
    /// sleep began in the preceding 32 hours, because the coordinates would be guesses.
    public func position(at t: Date) -> Position? {
        let i = main.partitionIndex { $0.onset > t }
        guard i > 0 else { return nil }
        let night = main[i - 1]
        let sinceOnset = t.timeIntervalSince(night.onset)
        guard sinceOnset < 32 * 3600 else { return nil }
        let asleep = t < night.wake
        return Position(isInMainSleep: asleep, isNapping: !asleep && otherAsleep.contains(t), day: night.wakeDate,
                        sinceWake: asleep ? nil : t.timeIntervalSince(night.wake), sinceOnset: sinceOnset)
    }

    /// Waking time for each day bounded by a main sleep on both sides. A day
    /// missing either boundary is not here and is reported separately.
    public func wakingDays() -> [(day: LocalDay, waking: IntervalSet)] {
        zip(main, main.dropFirst()).compactMap { night, next in
            guard next.wakeDate == night.wakeDate.advanced(by: 1), next.onset > night.wake else { return nil }
            let span = IntervalSet([.init(night.wake, next.onset)])
            return (night.wakeDate, span.subtracting(otherAsleep))
        }
    }
}
