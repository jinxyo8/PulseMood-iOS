import Foundation

/// How often each recovery result appears on the user's own past nights, for four limits.
/// It only counts. It never chooses a limit, and nothing of it is stored or shared.
public struct RecoveryCalibration: Hashable, Sendable {
    public typealias State = OvernightRecovery.State

    /// 1.0 is in use. 1.25 was added after the first simulation.
    public static let limits = [0.67, 1.0, 1.25, 1.5]
    public static let periods = [30, 90, 365]

    /// Up to yesterday: tonight's sleep may not be over.
    public let days: ClosedRange<LocalDay>
    /// All nights by the calendar.
    public var total: Int { days.upperBound.number - days.lowerBound.number + 1 }
    /// Nights with a main sleep.
    public private(set) var recorded = 0
    /// Nights with a result. The same for every limit, like everything here that isn't in `counts`.
    public private(set) var judged = 0
    /// Of the judged nights.
    public private(set) var lessCertain = 0
    /// Of the judged nights, those whose sleep duration can't be used.
    public private(set) var withoutSleepDuration = 0
    /// Judged nights that follow another judged night, by date.
    public private(set) var pairs = 0
    /// Why nights have no result. One night can have several causes.
    public private(set) var causes: [Cause: Int] = [:]
    /// In the order of `limits`.
    public private(set) var counts: [Count] = []
    /// For each limit, the result of each day.
    private var results: [[State]] = []

    public struct Count: Hashable, Sendable {
        public var limit: Double
        public var nights: [State: Int] = [:]
        /// The longest run of nights without a gap.
        public var longest: [State: Int] = [:]
        /// Of the pairs, those with two different results.
        public var changed = 0
        public var moreToLess = 0
        public var lessToMore = 0
        /// Which signal it was, on nights with one signal changed.
        public var single: [Signal: Int] = [:]
    }

    public enum Cause: CaseIterable, Sendable { case noSleep, missingReadings, shortHistory, similarNights, quality, comparison, watchChange }

    /// Nights that get another result with another limit.
    public struct Move: Hashable, Sendable {
        public var from: State
        public var to: State
        public var nights: Int
    }

    /// Whether there are enough nights to think about a limit. A rule of thumb, not statistics.
    public enum Evidence: Sendable { case tooLittle, exploratory, usable, good }

    public var evidence: Evidence { judged < 30 ? .tooLittle : judged < 60 ? .exploratory : judged < 90 ? .usable : .good }

    public init(_ trends: Trends, last count: Int) { self.init(trends.assessments, days: trends.today.advanced(by: -count)...trends.today.advanced(by: -1)) }

    /// Days that weren't calculated are left out.
    init(_ assessments: Assessments, days wanted: ClosedRange<LocalDay>) {
        let all = assessments.baselines.days
        days = max(wanted.lowerBound, all.lowerBound)...min(wanted.upperBound, all.upperBound)
        let list = (days.lowerBound.number...days.upperBound.number).map(LocalDay.init(number:))
        for limit in Self.limits {
            var parameters = RecoveryParameters()
            parameters.limit = limit
            let nights = list.map { OvernightRecovery(assessments, $0, parameters: parameters)! }
            if counts.isEmpty { countNights(nights, assessments) }
            counts.append(Self.count(nights, limit))
            results.append(nights.map(\.state))
        }
    }

    /// What the limit doesn't change.
    private mutating func countNights(_ nights: [OvernightRecovery], _ assessments: Assessments) {
        for (i, night) in nights.enumerated() {
            let hasSleep = assessments.baselines[.sleepDuration, night.day]?.observation.value != nil
            if hasSleep { recorded += 1 }
            guard night.state != .notEnoughData else {
                let obstacles = night.findings.filter { OvernightRecovery.required.contains($0.signal) }.flatMap(\.obstacles)
                for cause in hasSleep ? Set(obstacles.map(Cause.init)) : [.noSleep] { causes[cause, default: 0] += 1 }
                continue
            }
            judged += 1
            if night.certainty != .high { lessCertain += 1 }
            if night.findings.contains(where: { $0.signal == .sleepDuration && $0.direction == nil }) { withoutSleepDuration += 1 }
            if i > 0, nights[i - 1].state != .notEnoughData { pairs += 1 }
        }
    }

    private static func count(_ nights: [OvernightRecovery], _ limit: Double) -> Count {
        var out = Count(limit: limit), run = 0, last: State?
        for night in nights {
            let state = night.state
            out.nights[state, default: 0] += 1
            // A night without a result ends every run. It is never skipped.
            run = state == last ? run + 1 : 1
            out.longest[state] = max(out.longest[state] ?? 0, run)
            if let last, last != .notEnoughData, state != .notEnoughData, last != state {
                out.changed += 1
                if (last, state) == (.more, .less) { out.moreToLess += 1 }
                if (last, state) == (.less, .more) { out.lessToMore += 1 }
            }
            if state == .oneSignal, let signal = night.findings.first(where: { $0.vote != nil })?.signal { out.single[signal, default: 0] += 1 }
            last = state
        }
        return out
    }

    /// The nights whose result differs between two limits, the most frequent change first.
    public func moves(from a: Double, to b: Double) -> [Move] {
        guard let i = Self.limits.firstIndex(of: a), let j = Self.limits.firstIndex(of: b) else { return [] }
        var found: [Move: Int] = [:]
        for (x, y) in zip(results[i], results[j]) where x != y { found[Move(from: x, to: y, nights: 0), default: 0] += 1 }
        func place(_ s: State) -> Int { State.allCases.firstIndex(of: s)! }
        return found.map { Move(from: $0.from, to: $0.to, nights: $1) }
            .sorted { ($1.nights, place($0.from), place($0.to)) < ($0.nights, place($1.from), place($1.to)) }
    }
}

private extension RecoveryCalibration.Cause {
    init(_ reason: AssessmentReason) {
        self = switch reason {
        case .missing, .unavailable(.noValue): .missingReadings
        case .unavailable(.insufficientBaseline), .unavailable(.sparseWindow): .shortHistory
        case .unavailable(.lowDispersion), .unavailable(.zeroDispersion): .similarNights
        case .weakness(.deviceChange): .watchChange
        case .weakness(.incompleteReference), .weakness(.earlyBaseline), .weakness(.limitedReference), .weakness(.iqrFallback), .weakness(.timeZoneChange): .comparison
        case .unavailable(.incompleteReplay), .weakness: .quality
        }
    }
}
