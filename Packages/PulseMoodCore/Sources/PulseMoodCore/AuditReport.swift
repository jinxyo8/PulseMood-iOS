import Foundation

/// Aggregates only: no sample identifiers and no individual readings.
public struct AuditReport: Codable, Hashable, Sendable {
    public var parameters: AuditParameters
    public var timeZoneId: String
    public var firstDay: String
    public var lastDay: String
    public var dayCount: Int

    /// Types an earlier read had and this one didn't. Empty for a complete refresh.
    public var noLongerReadable: [MetricType]
    public var availability: [MetricAvailability]
    public var sources: [SourceSummary]
    public var deviceEvents: [DeviceEnvironmentRecord]
    public var nights: NightSummary
    public var cadence: Cadence
    public var hourly: [HourlyProbability]
    public var workoutImpact: WorkoutImpact
    public var distributions: [ContextDistribution]
    public var coordinates: CoordinateComparison
    public var sedentaryOverlap: Proportion
    public var coverage: CoverageSummary
    public var maturity: [ContextMaturity]
    public var feasibility: [FeasibilityRow]
    public var recommendation: ParameterRecommendation
    /// When the data was read, and the failed read since then, if any. Nil for sample data.
    public var readStatus: ReadStatus?

    public struct ReadStatus: Codable, Hashable, Sendable {
        public var readAt: Date
        public var failedAttempt: SavedAudit.FailedAttempt?
    }
}

extension AuditReport {
    public var mainWatch: SourceSummary? { sources.first(where: \.isPrimaryWatch) }
    public var isMainWatchChosen: Bool { parameters.primaryWatchKey != nil }
    /// Model of the watch the user chose, if nothing in this report came from it.
    public var chosenWatchWithoutData: String? {
        guard let key = parameters.primaryWatchKey, mainWatch?.key != key else { return nil }
        return key.split(separator: "|", maxSplits: 1).last.map(String.init)
    }
}

public struct Proportion: Codable, Hashable, Sendable {
    public var count: Int
    public var total: Int
    /// Nil when there is nothing to divide by.
    public var fraction: Double? { total > 0 ? Double(count) / Double(total) : nil }
    public init(_ count: Int, of total: Int) { self.count = count; self.total = total }
}

/// The three kinds of empty day are kept apart on purpose.
public struct MetricAvailability: Codable, Hashable, Sendable {
    public var metric: MetricType
    public var firstSampleDay: String?
    public var lastSampleDay: String?
    /// Days the user has not let the app read. Unknown, not empty.
    public var daysOutsideReadableRange: Int
    /// Readable days before the first record.
    public var daysBeforeFirstRecord: Int
    /// Days from the first record to the end of the window.
    public var daysInRange: Int
    public var coveredDays: Int
    public var samplesPerDay: Double?
    public var missingDayRate: Double?

    public var hasData: Bool { coveredDays > 0 }
    public static func noDataNotice(_ l: ReportLanguage) -> String {
        l == .chinese ? "没有可读数据（请检查健康权限或佩戴记录）" : "No readable data (verify Health permissions or wear history)"
    }
}

public struct SourceSummary: Codable, Hashable, Sendable {
    public var bundleId: String
    public var deviceModel: String
    public var osVersions: [String]
    public var isPrimaryWatch: Bool
    public var firstDay: String
    public var lastDay: String
    public var sampleCount: Int

    /// Same as `SampleSource.key`.
    public var key: String { bundleId + "|" + deviceModel }
    public var isAppleWatchHardware: Bool { deviceModel.hasPrefix("Watch") && bundleId.hasPrefix("com.apple.") }
}

public struct NightSummary: Codable, Hashable, Sendable {
    /// Nights possible since the first sleep or HRV record.
    public var possibleNights: Int
    public var nightsWithSleep: Int
    public var nightsWithHRV: Int
    public var nightsWithHRVAndHR: Int
    public var nightsWithMultiSignal: Int
    public var hrvPerNightMedian: Double?
    public var hrvPerNightP10: Double?
    public var hrvPerNightP90: Double?
    public var longSleepsOutsideWakeWindow: Int
}

/// How often HRV is recorded.
public struct Cadence: Codable, Hashable, Sendable {
    public struct Quantiles: Codable, Hashable, Sendable {
        public var p50, p75, p90, p95: Double
        init?(_ x: [Double]) {
            guard !x.isEmpty else { return nil }
            let s = x.sorted()
            p50 = Stats.quantile(sorted: s, 0.5)
            p75 = Stats.quantile(sorted: s, 0.75)
            p90 = Stats.quantile(sorted: s, 0.9)
            p95 = Stats.quantile(sorted: s, 0.95)
        }
    }
    public var samplesPerDay: Quantiles?
    public var intervalMinutesAll: Quantiles?
    public var intervalMinutesAwake: Quantiles?
    public var intervalMinutesAsleep: Quantiles?
    public var longestAwakeGapMinutes: Double?
    public var longestAsleepGapMinutes: Double?
}

/// Share of days with a valid HRV reading in this hour.
public struct HourlyProbability: Codable, Hashable, Sendable {
    public var hour: Int
    public var probability: Double?
}

/// How long workouts keep HRV away from its resting level.
public struct WorkoutImpact: Codable, Hashable, Sendable {
    public struct CurvePoint: Codable, Hashable, Sendable {
        public var fromMinute: Int
        public var toMinute: Int
        public var sampleCount: Int
        /// Median change from the resting daytime median, e.g. -0.2 = 20% lower.
        public var relativeChange: Double?
    }
    public var daytimeSamples: Int
    public var within30: Proportion
    public var within60: Proportion
    public var within90: Proportion
    public var curve: [CurvePoint]
    public var fittedTimeConstantMinutes: Double?
    public var recommendedExclusionMinutes: Double
    /// False when there was too little data and the default was kept.
    public var isPersonalized: Bool
}

/// Shape of the HRV values in one situation.
public struct ContextDistribution: Codable, Hashable, Sendable {
    public var context: ContextBucket
    public var sampleCount: Int
    public var medianMs: Double?
    public var medianLn: Double?
    public var madLn: Double?
    public var rawSkewness: Double?
    public var lnSkewness: Double?
    public var rawExcessKurtosis: Double?
    public var lnExcessKurtosis: Double?
    public var upperTailOutliers: Proportion
    /// MAD of ln(SDNN) in each consecutive 30-day block with at least 10 samples.
    public var madByBlock: [Double]
}

/// Which clock explains daytime HRV best.
public struct CoordinateComparison: Codable, Hashable, Sendable {
    public enum Coordinate: String, Codable, Sendable { case localClock, sinceWake, sinceSleepOnset }
    public struct Entry: Codable, Hashable, Sendable {
        public var coordinate: Coordinate
        public var pooledVariance: Double?
    }
    public var sampleCount: Int
    public var entries: [Entry]
    /// Nil when there are too few samples, or no coordinate is clearly better.
    public var best: Coordinate?
}

/// Waking time that falls soon after an HRV reading.
public struct CoverageSummary: Codable, Hashable, Sendable {
    public struct Row: Codable, Hashable, Sendable {
        public var minutes: Int
        public var raw: Double?
        public var effective: Double?
        /// Same measure over whole days without reliable sleep boundaries, known sleep removed.
        public var rawOnUnreliableDays: Double?
    }
    public var reliableDays: Int
    public var unreliableDays: Int
    public var wakingHours: Double
    public var rows: [Row]
    /// Daytime HRV samples removed by each filter.
    public var removedByFilter: [FilterCount]

    public struct FilterCount: Codable, Hashable, Sendable {
        public var flag: QualityFlag
        public var count: Int
    }
}

public struct ContextMaturity: Codable, Hashable, Sendable {
    public var context: ContextBucket
    public var validDays: Int
    public var validSamples: Int
    public var tier: MaturityTier
    /// At the observed rate, whether 60 days would be enough to reach L3.
    public var reachesL3In60Days: Bool
}

public enum Feature: String, Codable, CaseIterable, Sendable {
    case overnightRecovery, longTermTrend, overnightMultiSignal, intradayLoad, continuousStress
}

public struct FeasibilityRow: Codable, Hashable, Sendable {
    public enum Verdict: String, Codable, Sendable { case go, partial, `defer`, notViable }
    public var feature: Feature
    public var verdict: Verdict
    /// Measured value and the threshold it is held to: a share, or a day count for the trend.
    public var measured: Double?
    public var threshold: Double?
    /// Inputs this feature needs that the read didn't have. They lower the verdict,
    /// even when the measured share alone would pass.
    public var missingInputs: [MetricType] = []
}

/// Settings proposed for later features. Nothing is locked until the user confirms it.
public struct ParameterRecommendation: Codable, Hashable, Sendable {
    public var highFreshMinutes: Double
    public var mediumFreshMinutes: Double
    public var staleMinutes: Double
    /// What the measured gaps are, for judging the three cut-offs above.
    public var observedAwakeIntervals: Cadence.Quantiles?
    public var workoutExclusionMinutes: Double
    public var primaryCoordinate: CoordinateComparison.Coordinate
    public var sparseContexts: [ContextBucket]
    public var enabledFeatures: [Feature]
}

extension AuditReport {
    /// Stable byte-for-byte output for identical input.
    public func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }
}
