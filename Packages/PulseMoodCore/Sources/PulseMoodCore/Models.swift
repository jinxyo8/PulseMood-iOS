import Foundation

/// Every HealthKit type the audit reads.
public enum MetricType: String, Codable, CodingKeyRepresentable, CaseIterable, Sendable {
    case hrvSDNN, heartRate, restingHeartRate, sleepAnalysis, workouts
    case wristTemperature, respiratoryRate, stepCount
    case dietaryCaffeine, dietaryWater, mindfulSession

    public var displayName: String {
        switch self {
        case .hrvSDNN: "HRV (SDNN)"
        case .heartRate: "Heart Rate"
        case .restingHeartRate: "Resting Heart Rate"
        case .sleepAnalysis: "Sleep Analysis"
        case .workouts: "Workouts"
        case .wristTemperature: "Sleeping Wrist Temp"
        case .respiratoryRate: "Respiratory Rate"
        case .stepCount: "Step Count"
        case .dietaryCaffeine: "Dietary Caffeine"
        case .dietaryWater: "Dietary Water"
        case .mindfulSession: "Mindful Session"
        }
    }

    /// Metrics that only exist when the user does something. A day without one
    /// is not a missing day, so no missing-day rate is reported.
    public var isEventBased: Bool {
        switch self {
        case .workouts, .dietaryCaffeine, .dietaryWater, .mindfulSession: true
        default: false
        }
    }

    /// The signals planned features build recovery, load and trends from. The rest only support them.
    public var isCore: Bool {
        switch self {
        case .hrvSDNN, .heartRate, .restingHeartRate, .sleepAnalysis, .stepCount: true
        default: false
        }
    }
}

public struct SampleSource: Codable, Hashable, Sendable {
    public var bundleId: String
    /// Hardware identifier, e.g. "Watch7,5" or "iPhone17,1". Empty when HealthKit gives none.
    public var deviceModel: String
    public var osVersion: String

    public init(bundleId: String, deviceModel: String, osVersion: String) {
        self.bundleId = bundleId
        self.deviceModel = deviceModel
        self.osVersion = osVersion
    }

    /// Samples the system itself wrote from an Apple Watch. A third-party app
    /// running on the watch does not count.
    public var isAppleWatchHardware: Bool {
        deviceModel.hasPrefix("Watch") && bundleId.hasPrefix("com.apple.")
    }

    /// Identity of the source, ignoring the OS version so an update is not a new device.
    public var key: String { bundleId + "|" + deviceModel }

    /// The same as `isAppleWatchHardware`, where only the key is left.
    static func isAppleWatch(key: String) -> Bool { key.hasPrefix("com.apple.") && key.contains("|Watch") }
}

/// A timed numeric reading. Units: ms (HRV), bpm, °C, breaths/min, steps, mg, mL.
public struct QuantitySample: Codable, Hashable, Sendable {
    public var id: UUID
    public var metric: MetricType
    public var value: Double
    public var start: Date
    public var end: Date
    public var source: SampleSource
    /// Time zone recorded with the sample, when HealthKit has one.
    public var timeZoneId: String?

    public init(id: UUID = UUID(), metric: MetricType, value: Double, start: Date, end: Date? = nil,
                source: SampleSource, timeZoneId: String? = nil) {
        self.id = id
        self.metric = metric
        self.value = value
        self.start = start
        self.end = end ?? start
        self.source = source
        self.timeZoneId = timeZoneId
    }
}

public enum SleepStage: String, Codable, Sendable {
    case inBed, awake, core, deep, rem, unspecified

    public var isAsleep: Bool { self == .core || self == .deep || self == .rem || self == .unspecified }
    /// Stages allowed to feed sleeping heart rate.
    public var isConfirmedStage: Bool { self == .core || self == .deep || self == .rem }
}

public struct SleepSegment: Codable, Hashable, Sendable {
    public var id: UUID
    public var stage: SleepStage
    public var start: Date
    public var end: Date
    public var source: SampleSource
    public var timeZoneId: String?

    public init(id: UUID = UUID(), stage: SleepStage, start: Date, end: Date,
                source: SampleSource, timeZoneId: String? = nil) {
        self.id = id
        self.stage = stage
        self.start = start
        self.end = end
        self.source = source
        self.timeZoneId = timeZoneId
    }
}

public struct WorkoutRecord: Codable, Hashable, Sendable {
    public var id: UUID
    public var activity: String
    public var start: Date
    public var end: Date
    public var source: SampleSource

    public init(id: UUID = UUID(), activity: String, start: Date, end: Date, source: SampleSource) {
        self.id = id
        self.activity = activity
        self.start = start
        self.end = end
        self.source = source
    }
}

public struct MindfulRecord: Codable, Hashable, Sendable {
    public var id: UUID
    public var start: Date
    public var end: Date
    public var source: SampleSource
    /// True only when PulseMood itself logged paced breathing. HealthKit does
    /// not say what kind of session it was, so everything else is a potential confounder.
    public var isConfirmedPacedBreathing: Bool

    public init(id: UUID = UUID(), start: Date, end: Date, source: SampleSource,
                isConfirmedPacedBreathing: Bool = false) {
        self.id = id
        self.start = start
        self.end = end
        self.source = source
        self.isConfirmedPacedBreathing = isConfirmedPacedBreathing
    }
}

/// A frozen copy of everything the audit reads. The same snapshot with the same
/// `AuditParameters` always gives the same report (TC-06).
public struct HealthSnapshot: Codable, Sendable {
    public var windowStart: Date
    public var windowEnd: Date
    /// Zone used wherever no sample carries its own.
    public var defaultTimeZoneId: String
    /// Earliest date the user lets the app read, per metric. iOS 27 reports this
    /// only for limited access, so a missing entry means "no known limit".
    public var readableFrom: [MetricType: Date]
    public var quantities: [QuantitySample]
    public var sleep: [SleepSegment]
    public var workouts: [WorkoutRecord]
    public var mindful: [MindfulRecord]

    public init(windowStart: Date, windowEnd: Date, defaultTimeZoneId: String,
                readableFrom: [MetricType: Date] = [:], quantities: [QuantitySample] = [],
                sleep: [SleepSegment] = [], workouts: [WorkoutRecord] = [], mindful: [MindfulRecord] = []) {
        self.windowStart = windowStart
        self.windowEnd = windowEnd
        self.defaultTimeZoneId = defaultTimeZoneId
        self.readableFrom = readableFrom
        self.quantities = quantities
        self.sleep = sleep
        self.workouts = workouts
        self.mindful = mindful
    }

    /// Nothing at all came back: no access, or no history. HealthKit doesn't say which.
    public var isEmpty: Bool { quantities.isEmpty && sleep.isEmpty && workouts.isEmpty && mindful.isEmpty }
}

/// Every tunable in one place, so a report can state exactly what produced it.
public struct AuditParameters: Codable, Hashable, Sendable {
    public var algorithmVersion = "0.1.2"
    public var parameterVersion = "3.1.1-defaults"

    /// Source key the user picked as their main watch. Nil, or without data here: the watch with the latest sample.
    public var primaryWatchKey: String?
    public var instantDedupSeconds: Double = 15
    public var intervalDedupOverlap: Double = 0.5

    public var workoutExclusionMinutes: Double = 90
    public var staleMinutes: Double = 180
    public var highFreshMinutes: Double = 30
    public var mediumFreshMinutes: Double = 90

    public var sedentaryWindowMinutes: Double = 15
    public var sedentaryMaxSteps: Double = 30
    public var sedentaryWorkoutGapMinutes: Double = 60
    public var sedentaryMinHeartRates: Int = 2

    public var minSDNN: Double = 5
    public var maxSDNN: Double = 300
    public var upperSpikeZ: Double = 3.5
    /// See ADR-0002.
    public var dispersionFallback: RobustScale.Fallback = .iqrThenUnknown

    // Assumptions, listed in docs/algorithms/data-audit.md.
    public var sleepMergeGapMinutes: Double = 90
    public var minMainSleepHours: Double = 3
    /// How much lower the variance must be before leaving local clock time.
    public var coordinateMinGain: Double = 0.05

    public init() {}
}
