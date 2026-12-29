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

/// Blocks notifications for anything learned late.
public enum BackfillGuard {
    public static func mayNotify(measuredAt: Date, firstObservedAt: Date,
                                 parameters: AuditParameters = .init()) -> Bool {
        let delay = firstObservedAt.timeIntervalSince(measuredAt)
        return delay >= 0 && delay <= parameters.staleMinutes * 60
    }
}
