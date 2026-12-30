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
    /// Most nights in a row without a suggestion.
    public private(set) var longestWithout = 0

    public init(_ rule: SuggestionRule, _ trends: Trends, last count: Int) {
        self.init(rule, trends.assessments, days: trends.today.advanced(by: -count)...trends.today.advanced(by: -1))
    }

    /// The two nights before the first day are used if they were calculated.
    init(_ rule: SuggestionRule, _ assessments: Assessments, days wanted: ClosedRange<LocalDay>) {
        let all = assessments.baselines.days
        let days = max(wanted.lowerBound, all.lowerBound)...min(wanted.upperBound, all.upperBound)
        let from = max(all.lowerBound.number, days.lowerBound.number - SuggestionRule.nights + 1)
        let nights = (from...days.upperBound.number).map { n in
            let night = OvernightRecovery(assessments, LocalDay(number: n))!
            return (state: night.state, certainty: night.certainty)
        }
        self.init(rule, nights, first: LocalDay(number: from), counting: days)
    }

    package init(_ rule: SuggestionRule, _ nights: [(state: OvernightRecovery.State, certainty: ConfidenceTier)], first: LocalDay, counting days: ClosedRange<LocalDay>) {
        self.rule = rule
        total = days.upperBound.number - days.lowerBound.number + 1
        var without = 0
        for number in days.lowerBound.number...days.upperBound.number {
            let i = number - first.number, day = LocalDay(number: number)
            var isSuggested = false
            switch rule.verdict(Array(nights[max(0, i - SuggestionRule.nights + 1)...i])) {
            case .notEligible: break
            case .nothing: eligible += 1
            case .candidate:
                eligible += 1
                candidates += 1
                if let last = suggestions.last, number - last.number < SuggestionRule.pause {
                    inPause += 1
                } else if suggestions.count(where: { number - $0.number < SuggestionRule.window }) >= SuggestionRule.mostInWindow {
                    overLimit += 1
                } else {
                    suggestions.append(day)
                    isSuggested = true
                }
            }
            without = isSuggested ? 0 : without + 1
            longestWithout = max(longestWithout, without)
        }
    }

    /// Whether the app could have known by the end of that day. Late data never leads to a suggestion afterwards.
    public enum Timing: Hashable, Sendable {
        case inTime, late
        /// There was no complete record yet, so nobody can say.
        case beforeTheRecord
    }

    public static func timing(of day: LocalDay, _ rule: SuggestionRule, in history: RecordHistory, now: Date) throws -> Timing {
        let days = day.advanced(by: 1 - SuggestionRule.nights)...day
        let known: Baselines
        do {
            known = try Baselines.asKnown(history, days: days, at: DayEnd(day, in: history, now: now).lastMoment)
        } catch { return .beforeTheRecord }
        try Task.checkCancellation()
        let all = Assessments(known)
        let nights = (days.lowerBound.number...days.upperBound.number).compactMap { OvernightRecovery(all, LocalDay(number: $0)) }
        return rule.verdict(nights.map { ($0.state, $0.certainty) }) == .candidate ? .inTime : .late
    }
}
