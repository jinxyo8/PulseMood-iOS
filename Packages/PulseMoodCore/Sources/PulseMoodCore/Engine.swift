import Foundation

// MARK: Maturity

public enum MaturityTier: Int, Codable, Comparable, CaseIterable, Sendable {
    case l0, l1, l2, l3, l4
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    public var label: String { "L\(rawValue)" }

    static func from(days: Int) -> MaturityTier {
        switch days { case ..<7: .l0; case ..<14: .l1; case ..<30: .l2; case ..<60: .l3; default: .l4 }
    }

    static func from(samples: Int) -> MaturityTier {
        switch samples { case ..<10: .l0; case ..<30: .l1; case ..<60: .l2; case ..<120: .l3; default: .l4 }
    }

    /// Overnight: one value per night, so the daytime sample counts do not apply (TC-08).
    public static func overnight(cumulativeNights: Int, nightsInLast90Days: Int) -> MaturityTier {
        min(from(days: cumulativeNights), from(days: nightsInLast90Days))
    }

    /// Daytime: the lower of the two tiers.
    public static func daytime(days: Int, samples: Int) -> MaturityTier {
        min(from(days: days), from(samples: samples))
    }
}

// MARK: Freshness

public enum ConfidenceTier: String, Codable, Sendable { case high, medium, low, unknown }

public struct Freshness: Hashable, Sendable {
    public var tier: ConfidenceTier
    public var reason: String?

    public init(sampleTime: Date, now: Date, parameters p: AuditParameters = .init()) {
        let minutes = now.timeIntervalSince(sampleTime) / 60
        switch minutes {
        case ..<0: (tier, reason) = (.unknown, "sample_in_future")
        case ...p.highFreshMinutes: (tier, reason) = (.high, nil)
        case ...p.mediumFreshMinutes: (tier, reason) = (.medium, nil)
        case ...p.staleMinutes: (tier, reason) = (.low, nil)
        default: (tier, reason) = (.unknown, "data_stale")
        }
    }
}

// MARK: Device changes (TC-15)

public struct DeviceEnvironmentRecord: Codable, Hashable, Sendable {
    public var detectedAt: Date
    public var watchModel: String
    public var watchOSVersion: String
    /// False for the first watch seen; true for each later model or OS version.
    public var needsComparabilityReview: Bool

    public static func detect(in samples: [QuantitySample]) -> [DeviceEnvironmentRecord] {
        var first: [String: QuantitySample] = [:]
        for s in samples where s.source.isAppleWatchHardware {
            let key = s.source.deviceModel + "|" + s.source.osVersion
            if let f = first[key], !Deduplicator.order(s, f) { continue }
            first[key] = s
        }
        return first.values.sorted(by: Deduplicator.order).enumerated().map { i, s in
            .init(detectedAt: s.start, watchModel: s.source.deviceModel,
                  watchOSVersion: s.source.osVersion, needsComparabilityReview: i > 0)
        }
    }
}

// MARK: Incremental sync (TC-04B, TC-12, TC-13, TC-14)

/// In-memory rules for applying HealthKit changes. Storage with
/// the same behaviour is planned, not built.
public struct SampleLedger: Sendable {
    public struct Entry: Hashable, Sendable {
        public var sample: QuantitySample
        public var firstObservedAt: Date
    }

    /// What remains after a deletion: no value, no identifier, only the day of the gap.
    public struct Tombstone: Codable, Hashable, Sendable {
        public var metric: MetricType
        public var day: LocalDay
        public var deletedAt: Date
    }

    public enum ReplayStatus: Hashable, Sendable {
        case complete
        case incomplete(reason: String)
    }

    public private(set) var entries: [UUID: Entry] = [:]
    public private(set) var tombstones: [Tombstone] = []
    private var derived: [UUID: Set<UUID>] = [:]

    public init() {}

    public var active: [QuantitySample] { entries.values.map(\.sample).sorted(by: Deduplicator.order) }
    public var derivedIDs: Set<UUID> { Set(derived.keys) }

    /// Applies one anchored-query result. Repeating the same call changes nothing.
    /// Returns the ids of derived records purged with the deleted samples.
    @discardableResult
    public mutating func apply(inserted: [QuantitySample], deleted: [UUID], observedAt: Date,
                               zone: TimeZone) -> Set<UUID> {
        for s in inserted where entries[s.id] == nil && !deleted.contains(s.id) {
            entries[s.id] = Entry(sample: s, firstObservedAt: observedAt)
        }
        var purged: Set<UUID> = []
        for id in deleted {
            guard let entry = entries.removeValue(forKey: id) else { continue }
            tombstones.append(.init(metric: entry.sample.metric, day: LocalDay(entry.sample.start, in: zone),
                                    deletedAt: observedAt))
            for (record, inputs) in derived where inputs.contains(id) { purged.insert(record) }
        }
        for id in purged { derived[id] = nil }
        return purged
    }

    /// Links a derived record (baseline, decision) to its inputs so deletions cascade.
    public mutating func recordDerived(_ id: UUID, from inputs: Set<UUID>) { derived[id] = inputs }

    /// Point-in-time view: only what the app had seen by `time`.
    public func replay(asOf time: Date, days: ClosedRange<LocalDay>, zone: TimeZone)
        -> (samples: [QuantitySample], status: ReplayStatus) {
        let samples = entries.values
            .filter { $0.firstObservedAt <= time && days.contains(LocalDay($0.sample.start, in: zone)) }
            .map(\.sample).sorted(by: Deduplicator.order)
        // A record deleted after `time` was visible then and can no longer be shown.
        let hasGap = tombstones.contains { days.contains($0.day) && $0.deletedAt > time }
        return (samples, hasGap ? .incomplete(reason: "incomplete_replay (data purged)") : .complete)
    }
}

/// Blocks notifications for anything learned late.
public enum BackfillGuard {
    public static func mayNotify(measuredAt: Date, firstObservedAt: Date,
                                 parameters: AuditParameters = .init()) -> Bool {
        let delay = firstObservedAt.timeIntervalSince(measuredAt)
        return delay >= 0 && delay <= parameters.staleMinutes * 60
    }
}
