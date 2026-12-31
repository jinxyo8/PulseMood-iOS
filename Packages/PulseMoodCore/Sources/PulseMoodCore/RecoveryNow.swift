import Foundation

/// The night that Today is about at a certain moment.
public enum RecoveryNow: Hashable, Sendable {
    case night(OvernightRecovery, Times)
    /// Nothing new. Why today has no night, if that is known.
    case nothingNew(MissingReason?)

    /// Until when a night counts, by the clock of the place where it ended. Travelling, reading Health again or
    /// sending it later changes none of this.
    public struct Times: Hashable, Sendable {
        /// Midnight. From here on, the night is shown with its date.
        public let datedFrom: Date
        /// Noon of the next day.
        public let validUntil: Date
        /// Midnight after that, so never more than 48 hours after the night ended.
        public let expiresAt: Date

        init(_ night: LocalDay, in zone: TimeZone) {
            datedFrom = DayEnd.midnight(after: night, in: zone)
            validUntil = Recency.nextChange(after: datedFrom, in: zone)
            expiresAt = DayEnd.midnight(after: night.advanced(by: 1), in: zone)
        }
    }

    /// `zone` only says which day it is here. Never goes back further than the newest night.
    public init(_ trends: Trends, now: Date, zone: TimeZone, parameters: RecoveryParameters = .init()) {
        let all = trends.assessments, today = LocalDay(now, in: zone)
        self = .nothingNew(all.baselines[.sleepDuration, today]?.observation.missing)
        guard let day = [today, today.advanced(by: -1)].first(where: all.hasNight),
              let slept = all.baselines[.sleepDuration, day]?.observation.timeZoneId,
              let night = OvernightRecovery(all, day, parameters: parameters) else { return }
        let times = Times(day, in: TimeZone(identifier: slept) ?? zone)
        if now < times.validUntil { self = .night(night, times) }
    }
}

/// The result as codes and times, without any measured value. Today opens with it, and the Watch gets nothing else.
/// It is still health information. Rules: docs/algorithms/today-screen.md.
public struct RecoverySnapshot: Codable, Hashable, Sendable {
    public static let schema = 1
    /// Another version of any rule makes a saved one out of date.
    public static var rules: String { [DailyParameters().parameterVersion, AssessmentParameters().version, RecoveryParameters().version].joined(separator: " ") }

    public enum Kind: String, Codable, Sendable {
        case result
        /// There is no new night.
        case unavailable
        /// Everything before it has to go.
        case cleared
    }

    public struct Reading: Codable, Hashable, Sendable {
        public var signal: Signal
        /// Nil when it couldn't be used.
        public var direction: OvernightRecovery.Direction?
    }

    public private(set) var schema = Self.schema
    /// Which record it comes from, by the second it began. After everything was deleted, nothing older counts.
    public let record: Int
    /// Goes up with every snapshot.
    public private(set) var number: Int
    public let kind: Kind
    public private(set) var rules = Self.rules
    /// The day of waking up.
    public private(set) var night: LocalDay?
    public private(set) var state: OvernightRecovery.State?
    public private(set) var certainty: ConfidenceTier?
    public private(set) var readings: [Reading] = []
    public private(set) var causes: [OvernightRecovery.Cause] = []
    /// When the record was last up to date.
    public private(set) var healthReadAt: Date?
    public let madeAt: Date
    /// From this midnight on, the night is shown with its date.
    public private(set) var datedFrom: Date?
    /// Noon of the next day. All three moments follow from the night alone, so nothing moves them.
    public private(set) var validUntil: Date?
    /// Whatever happens, never used after this.
    public let expiresAt: Date

    private init(_ kind: Kind, record: Int, number: Int, now: Date, expiresAt: Date? = nil) {
        (self.kind, self.record, self.number, madeAt, self.expiresAt) = (kind, record, number, now, expiresAt ?? now.addingTimeInterval(48 * 3600))
    }

    public init(_ recovery: RecoveryNow, record: Int, number: Int, healthReadAt: Date?, now: Date) {
        guard case .night(let night, let times) = recovery else {
            self.init(.unavailable, record: record, number: number, now: now)
            self.healthReadAt = healthReadAt
            return
        }
        self.init(.result, record: record, number: number, now: now, expiresAt: times.expiresAt)
        self.healthReadAt = healthReadAt
        (self.night, state, certainty, causes) = (night.day, night.state, night.certainty, night.causes)
        readings = night.findings.map { Reading(signal: $0.signal, direction: $0.direction) }
        (datedFrom, validUntil) = (times.datedFrom, times.validUntil)
    }

    public static func cleared(record: Int, number: Int, now: Date) -> RecoverySnapshot { .init(.cleared, record: record, number: number, now: now) }

    /// The same result, sent anew.
    func renumbered(_ number: Int) -> RecoverySnapshot {
        var copy = self
        copy.number = number
        return copy
    }

    /// For pictures of the screens. It comes from nobody's data.
    public static func madeUp(_ state: OvernightRecovery.State, isDated: Bool = false, now: Date, zone: TimeZone) -> RecoverySnapshot {
        let today = LocalDay(now, in: zone), hour = 3600.0
        var made = RecoverySnapshot(.result, record: 0, number: number(after: 0, now: now), now: now, expiresAt: now.addingTimeInterval(30 * hour))
        (made.night, made.state, made.healthReadAt) = (isDated ? today.advanced(by: -1) : today, state, now.addingTimeInterval(-hour / 2))
        (made.datedFrom, made.validUntil) = (now.addingTimeInterval(isDated ? -hour : 6 * hour), now.addingTimeInterval(12 * hour))
        let directions: [OvernightRecovery.Direction?] = switch state {
        case .more: [.clearlyHigher, .clearlyLower, .similar]
        case .usual: [.similar, .similar, .similar]
        case .less: [.clearlyLower, .clearlyHigher, .similar]
        case .oneSignal: [.similar, .similar, .clearlyLower]
        case .disagree: [.clearlyHigher, .clearlyHigher, .similar]
        case .notEnoughData: [nil, .similar, .similar]
        }
        made.readings = zip(OvernightRecovery.signals, directions).map { Reading(signal: $0, direction: $1) }
        made.certainty = state == .notEnoughData ? .unknown : state == .less ? .medium : .high
        made.causes = state == .notEnoughData ? [.missingReadings] : []
        return made
    }

    /// Never the same or lower, also when the last number is lost with a restored iPhone.
    public static func number(after last: Int, now: Date) -> Int { max(last + 1, Int(now.timeIntervalSince1970)) }

    // MARK: Using it

    /// An older one never comes back, and neither does anything from before a deletion.
    public func replaces(_ old: RecoverySnapshot?) -> Bool { old.map { (record, number) > ($0.record, $0.number) } ?? true }

    public enum Phase: Hashable, Sendable { case lastNight, dated, nothingNew }

    public func phase(at now: Date) -> Phase {
        // A clock set back must not keep it alive.
        guard kind == .result, let datedFrom, let validUntil, now < min(validUntil, expiresAt), now > madeAt.addingTimeInterval(-3600) else { return .nothingNew }
        return now < datedFrom ? .lastNight : .dated
    }

    /// The moments at which `phase` changes, for a watch face that plans ahead.
    public func changes(after now: Date) -> [Date] {
        guard kind == .result, let datedFrom, let validUntil else { return [] }
        return [datedFrom, min(validUntil, expiresAt)].filter { $0 > now && $0 <= expiresAt }
    }

    /// Whether Today may open with it. Nothing changes this but the app itself, which throws it away with everything it was made from.
    public func isUsable(at now: Date) -> Bool { rules == Self.rules && phase(at: now) != .nothingNew }

    public struct Newer: Error {}

    public func encoded() throws -> Data { try JSONEncoder().encode(self) }

    /// Throws `Newer` for one that a later version of the app has sent. It is never guessed at.
    public static func decode(_ data: Data) throws -> RecoverySnapshot {
        struct Version: Decodable { var schema: Int }
        guard try JSONDecoder().decode(Version.self, from: data).schema <= schema else { throw Newer() }
        return try JSONDecoder().decode(Self.self, from: data)
    }
}
