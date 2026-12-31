import Foundation

/// When the app would suggest a minute of breathing because of the last nights. It only counts: nothing is shown or sent then.
/// Real suggestions would need the user's own yes. Rules: docs/algorithms/breathing-and-reminders.md.
public struct SuggestionRule: Hashable, Sendable {
    /// Nights in a row, by date. A night without a result breaks them.
    public static let nights = 3
    /// Days after a suggestion without another one.
    public static let pause = 7
    public static let window = 30
    public static let mostInWindow = 4

    /// How many of the three have to be "less than usual". The newest is always one of them.
    public var needed: Int

    public static let proposed = SuggestionRule(needed: 2)
    public static let stricter = SuggestionRule(needed: 3)

    public enum Verdict: Hashable, Sendable {
        /// A night without a result, or the newest rests on limited data.
        case notEligible
        case nothing
        case candidate
    }

    /// `last` are the three nights, oldest first.
    public func verdict(_ last: [(state: OvernightRecovery.State, certainty: ConfidenceTier)]) -> Verdict {
        guard last.count == Self.nights, last.allSatisfy({ $0.state != .notEnoughData }), last.last?.certainty == .high else { return .notEligible }
        return last.last?.state == .less && last.count { $0.state == .less } >= needed ? .candidate : .nothing
    }
}

/// What a rule would have done on past nights, each looked at once.
public struct SuggestionCount: Hashable, Sendable {
    public let rule: SuggestionRule
    public let total: Int
    public private(set) var eligible = 0
    /// Before the pause and the limit.
    public private(set) var candidates = 0
    public private(set) var inPause = 0
    public private(set) var overLimit = 0
    /// What is left.
    public private(set) var suggestions: [LocalDay] = []
    /// Most nights in a row without a suggestion, within the period.
    public private(set) var longestWithout = 0

    public init(_ rule: SuggestionRule, _ trends: Trends, last count: Int) {
        self.init(rule, trends.assessments, days: trends.today.advanced(by: -count)...trends.today.advanced(by: -1))
    }

    init(_ rule: SuggestionRule, _ assessments: Assessments, days wanted: ClosedRange<LocalDay>) {
        let all = assessments.baselines.days
        let days = max(wanted.lowerBound, all.lowerBound)...min(wanted.upperBound, all.upperBound)
        let nights = (all.lowerBound.number...days.upperBound.number).map { n in
            let night = OvernightRecovery(assessments, LocalDay(number: n))!
            return (state: night.state, certainty: night.certainty)
        }
        self.init(rule, nights, first: all.lowerBound, counting: days)
    }

    /// Always decides from the first night on and only then looks at the period. Otherwise a shorter period would forget
    /// an earlier suggestion and its pause, and give another answer for the same night.
    package init(_ rule: SuggestionRule, _ nights: [(state: OvernightRecovery.State, certainty: ConfidenceTier)], first: LocalDay, counting days: ClosedRange<LocalDay>) {
        self.rule = rule
        total = days.upperBound.number - days.lowerBound.number + 1
        var made: [Int] = [], without = 0
        for i in 0...(days.upperBound.number - first.number) {
            let number = first.number + i, isCounted = days.contains(LocalDay(number: number))
            let verdict = rule.verdict(Array(nights[max(0, i - SuggestionRule.nights + 1)...i]))
            let isInPause = made.last.map { number - $0 < SuggestionRule.pause } ?? false
            let isOverLimit = made.count { number - $0 < SuggestionRule.window } >= SuggestionRule.mostInWindow
            let isSuggested = verdict == .candidate && !isInPause && !isOverLimit
            if isSuggested { made.append(number) }
            guard isCounted else { continue }
            if verdict != .notEligible { eligible += 1 }
            if verdict == .candidate {
                candidates += 1
                if isInPause { inPause += 1 } else if isOverLimit { overLimit += 1 }
            }
            if isSuggested { suggestions.append(LocalDay(number: number)) }
            without = isSuggested ? 0 : without + 1
            longestWithout = max(longestWithout, without)
        }
    }

    /// Whether the three nights already fulfilled the rule with what was known by the end of that day. It leaves out the pause
    /// and the limit as they were then, so it doesn't say that a suggestion could have been delivered.
    public enum Timing: Hashable, Sendable {
        case eligible, notEligible
        /// There was no complete record yet.
        case beforeTheRecord
        /// Something was deleted since or can't be read now, or the end of the day is only a guess.
        case unknown
    }

    public static func timing(of day: LocalDay, _ rule: SuggestionRule, in history: RecordHistory, now: Date) throws -> Timing {
        let days = day.advanced(by: 1 - SuggestionRule.nights)...day, end = DayEnd(day, in: history, now: now)
        let known: Baselines
        do throws(DailyValues.NotReady) {
            known = try Baselines.asKnown(history, days: days, at: end.lastMoment)
        } catch {
            switch error { case .beforeTheRecord, .firstImportUnfinished: return .beforeTheRecord }
        }
        try Task.checkCancellation()
        let list = (days.lowerBound.number...days.upperBound.number).map(LocalDay.init(number:))
        let isComplete = list.allSatisfy { day in
            OvernightRecovery.signals.allSatisfy { signal in
                guard let b = known[signal, day] else { return false }
                return !b.observation.isIncomplete && b.month.incomplete == 0 && b.month.lost == 0
            }
        }
        guard isComplete, end.doubt == nil else { return .unknown }
        let all = Assessments(known), nights = list.compactMap { OvernightRecovery(all, $0) }
        return rule.verdict(nights.map { ($0.state, $0.certainty) }) == .candidate ? .eligible : .notEligible
    }
}
