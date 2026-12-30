import Foundation

/// Provisional, like every number here, until checked against real data.
public struct RecoveryParameters: Hashable, Sendable {
    public var version = "0.3.0-provisional"
    /// A signal has to be further from the usual than this, in spreads of the last 30 nights.
    public var limit = 1.0

    public init() {}
}

/// How the last night compares with the user's own recent nights, in words and never as a number.
/// It describes measurements. It doesn't say that someone is healthy, rested or ready for anything.
/// Rules: docs/algorithms/overnight-recovery.md.
public struct OvernightRecovery: Hashable, Sendable {
    public enum State: String, CaseIterable, Codable, Sendable {
        case more, usual, less
        /// One signal stands out alone. Calling that usual could reassure wrongly.
        case oneSignal = "one_signal"
        case disagree
        case notEnoughData = "not_enough_data"
    }

    /// Against the last 30 nights. "Clearly" is further than the limit, which isn't the same as the words in Trends.
    public enum Direction: String, CaseIterable, Codable, Sendable { case clearlyHigher, clearlyLower, similar }

    public enum Vote: Hashable, Sendable { case more, less }

    /// Why there isn't enough data, in groups. The exact reasons are in `Finding.obstacles`.
    public enum Cause: String, CaseIterable, Codable, Sendable {
        /// There was no main sleep.
        case noSleep = "no_sleep"
        case missingReadings = "missing_readings"
        case shortHistory = "short_history"
        /// The last nights hardly differ.
        case similarNights = "similar_nights"
        case quality
        case comparison
        case watchChange = "watch_change"
    }

    public struct Finding: Hashable, Sendable {
        public var signal: Signal
        /// Nil when the signal can't be used. Why is in `obstacles`.
        public var direction: Direction?
        /// The most serious first. Empty when the signal is used.
        public var obstacles: [AssessmentReason]
        public var vote: Vote? { direction.flatMap { OvernightRecovery.vote(signal, $0) } }
    }

    /// The day of waking up.
    public let day: LocalDay
    public let state: State
    /// HRV, sleeping heart rate and sleep duration, in this order.
    public let findings: [Finding]
    /// High or Medium, by the weakest signal that was used. Medium at most without a sleep duration.
    /// Unknown when there isn't enough data. Apart from the state, and it says nothing about how old the night is.
    public let certainty: ConfidenceTier
    public let parameters: RecoveryParameters

    public static let signals: [Signal] = [.overnightHRV, .sleepingHeartRate, .sleepDuration]
    /// Without one of these there is no result.
    public static let required: Set<Signal> = [.overnightHRV, .sleepingHeartRate]

    /// Nil for a day that wasn't calculated.
    public init?(_ assessments: Assessments, _ day: LocalDay, parameters: RecoveryParameters = .init()) {
        precondition(parameters.limit > 0)
        var findings: [Finding] = [], levels: [ConfidenceTier] = []
        for signal in Self.signals {
            guard let judged = assessments[signal, day], let baseline = assessments.baselines[signal, day] else { return nil }
            var finding = Finding(signal: signal, direction: nil, obstacles: Self.obstacles(judged))
            if finding.obstacles.isEmpty, let z = baseline.comparison?.zScore.value {
                finding.direction = z > parameters.limit ? .clearlyHigher : z < -parameters.limit ? .clearlyLower : .similar
                levels += [judged.quality.level, judged.confidence.level]
            }
            findings.append(finding)
        }
        let unusable = Set(findings.filter { $0.direction == nil }.map(\.signal))
        self.day = day
        self.findings = findings
        self.parameters = parameters
        state = unusable.isDisjoint(with: Self.required) ? Self.state(findings.compactMap(\.vote)) : .notEnoughData
        certainty = state == .notEnoughData ? .unknown : unusable.isEmpty && levels.allSatisfy { $0 == .high } ? .high : .medium
    }

    /// Why there is no result, in the order of `Cause`. Empty if there is one.
    public var causes: [Cause] {
        guard state == .notEnoughData else { return [] }
        let found = Set(findings.filter { Self.required.contains($0.signal) }.flatMap(\.obstacles).map(Cause.init))
        return Cause.allCases.filter(found.contains)
    }

    /// Longer sleep never counts as a good sign: it may be catching up on lost sleep.
    static func vote(_ signal: Signal, _ direction: Direction) -> Vote? {
        switch (signal, direction) {
        case (.overnightHRV, .clearlyHigher), (.sleepingHeartRate, .clearlyLower): .more
        case (.overnightHRV, .clearlyLower), (.sleepingHeartRate, .clearlyHigher), (.sleepDuration, .clearlyLower): .less
        default: nil
        }
    }

    /// Two or more that agree, with none against them.
    static func state(_ votes: [Vote]) -> State {
        let more = votes.count { $0 == .more }, less = votes.count - more
        return more > 0 && less > 0 ? .disagree : more > 1 ? .more : less > 1 ? .less : votes.isEmpty ? .usual : .oneSignal
    }

    /// Everything that makes the value or its comparison Low or Unknown.
    private static func obstacles(_ day: Assessments.Day) -> [AssessmentReason] {
        let quality = day.quality.obstacles
        // A missing value is told once, with its own reason.
        return quality + day.confidence.obstacles.filter { !(day.quality.level == .unknown && $0 == .unavailable(.noValue)) && !quality.contains($0) }
    }
}

private extension OvernightRecovery.Cause {
    init(_ reason: AssessmentReason) {
        self = switch reason {
        case .missing(.noSleep), .missing(.sleepTooShort), .missing(.sleepOutsideWindow): .noSleep
        case .missing, .unavailable(.noValue): .missingReadings
        case .unavailable(.insufficientBaseline), .unavailable(.sparseWindow): .shortHistory
        case .unavailable(.lowDispersion), .unavailable(.zeroDispersion): .similarNights
        case .weakness(.deviceChange): .watchChange
        case .weakness(.incompleteReference), .weakness(.earlyBaseline), .weakness(.limitedReference), .weakness(.iqrFallback), .weakness(.timeZoneChange): .comparison
        case .unavailable(.incompleteReplay), .weakness: .quality
        }
    }
}

extension Assessments {
    /// Whether a main sleep ended on this day.
    func hasNight(_ day: LocalDay) -> Bool { baselines[.sleepDuration, day]?.observation.value != nil }
}

private extension Assessment {
    var obstacles: [AssessmentReason] { findings.filter { $0.level == .low || $0.level == .unknown }.map(\.reason) }
}
