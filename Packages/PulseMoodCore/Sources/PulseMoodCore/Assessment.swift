import Foundation

/// Provisional, like every number here, until checked against real data.
public struct AssessmentParameters: Hashable, Sendable {
    public var version = "0.2.0-provisional"
    public var hrvReadings = Limits(low: 3, medium: 5)
    public var heartRateReadings = Limits(low: 10, medium: 30)
    public var coveredQuarters = Limits(low: 2, medium: 3)
    public var regularNights = 13
    public var referenceValues = 21
    public var sameWatchValues = 14
    /// From this share on, a weakness of single values is one of the whole.
    public var share = 1.0 / 3
    public var timeZoneChange = 2 * 3600

    public init() {}

    /// Below `low` is Low, below `medium` is Medium.
    public struct Limits: Hashable, Sendable {
        public var low: Int
        public var medium: Int
    }
}

/// Why a level isn't High. In order of importance among reasons of the same level.
public enum AssessmentReason: Hashable, Sendable {
    /// There is no value, so nothing to judge.
    case missing(MissingReason)
    case unavailable(BaselineReason)
    case weakness(Weakness)

    public enum Weakness: String, CaseIterable, Sendable {
        /// Something the value may depend on is gone.
        case incompleteReplay = "incomplete_replay"
        case fewHRVReadings = "few_hrv_readings"
        case fewSleepingHeartRateReadings = "few_sleeping_hr_readings"
        /// The readings cover only part of the night.
        case limitedSleepingHeartRateCoverage = "limited_sleeping_hr_coverage"
        case manyHRVExclusions = "many_hrv_exclusions"
        case noSleepStages = "no_sleep_stages"
        case limitedRegularNights = "limited_regular_nights"
        case deviceChange = "device_change"
        /// Too much of the history is gone.
        case incompleteReference = "incomplete_reference"
        /// Fewer than 30 values so far.
        case earlyBaseline = "early_baseline"
        case limitedReference = "limited_reference"
        case iqrFallback = "iqr_fallback"
        case timeZoneChange = "time_zone_change"
        /// The chosen watch had no data.
        case watchFallback = "watch_fallback"
        case watchAmbiguous = "watch_ambiguous"
        /// It isn't sure that the main watch made the values, or there is none.
        case sourceUncertain = "source_uncertain"
        case timeZoneUncertain = "time_zone_uncertain"
    }

    /// The same in every language.
    public var code: String {
        switch self {
        case .missing(let r): r.rawValue
        case .unavailable(let r): r.rawValue
        case .weakness(let r): r.rawValue
        }
    }
}

/// High, Medium, Low or Unknown. Never a number.
public struct Assessment: Hashable, Sendable {
    public struct Finding: Hashable, Sendable {
        public var reason: AssessmentReason
        /// The highest level this reason allows.
        public var level: ConfidenceTier
    }

    public let level: ConfidenceTier
    /// Everything that keeps it from being High, the most serious first.
    public let findings: [Finding]
    public let parameterVersion: String

    init(_ findings: [Finding], _ parameters: AssessmentParameters) {
        // Within a level, the order the rules are listed in.
        self.findings = findings.enumerated()
            .sorted { ($0.element.level.severity, Self.place($0.element), $0.offset) < ($1.element.level.severity, Self.place($1.element), $1.offset) }
            .map(\.element)
        level = self.findings.first?.level ?? .high
        parameterVersion = parameters.version
    }

    private static func place(_ f: Finding) -> Int {
        guard case .weakness(let w) = f.reason else { return -1 }
        return AssessmentReason.Weakness.allCases.firstIndex(of: w)!
    }
}

private extension ConfidenceTier {
    var severity: Int {
        switch self { case .unknown: 0; case .low: 1; case .medium: 2; case .high: 3 }
    }
}

private extension DailyValue {
    /// The watch that really made it. Being the main one isn't enough.
    var maker: String? { watch.inUse.flatMap { sources.contains($0) ? $0 : nil } }
}

/// Two separate answers for each day and signal. They never affect each other.
public struct Assessments: Hashable, Sendable {
    public struct Day: Hashable, Sendable {
        public var signal: Signal
        public var day: LocalDay
        /// Is this day's value reliable?
        public var quality: Assessment
        /// Is the comparison with the last 30 days reliable? For regularity, the median of those days.
        public var confidence: Assessment
    }

    public let baselines: Baselines
    public let parameters: AssessmentParameters
    /// In the order of the baselines.
    public let values: [Day]

    public init(_ baselines: Baselines, parameters: AssessmentParameters = .init()) {
        self.baselines = baselines
        self.parameters = parameters
        values = baselines.values.map {
            Day(signal: $0.signal, day: $0.day, quality: .init(Self.quality($0.observation, baselines, parameters), parameters),
                confidence: .init(Self.confidence($0, baselines, parameters), parameters))
        }
    }

    public subscript(_ signal: Signal, _ day: LocalDay) -> Day? {
        guard baselines.days.contains(day) else { return nil }
        return values[(day.number - baselines.days.lowerBound.number) * Signal.allCases.count + signal.position]
    }

    // MARK: The value of the day

    private static func quality(_ v: DailyValue, _ baselines: Baselines, _ p: AssessmentParameters) -> [Assessment.Finding] {
        var out: [Assessment.Finding] = []
        func add(_ w: AssessmentReason.Weakness, _ level: ConfidenceTier = .medium, if applies: Bool) {
            if applies { out.append(.init(reason: .weakness(w), level: level)) }
        }
        func add(_ w: AssessmentReason.Weakness, _ count: Int, _ limits: AssessmentParameters.Limits) {
            add(w, count < limits.low ? .low : .medium, if: count < limits.medium)
        }
        if v.value == nil, let missing = v.missing { out.append(.init(reason: .missing(missing), level: .unknown)) }
        add(.incompleteReplay, .low, if: v.isIncomplete)
        // Nothing more can be said about a value that isn't there.
        guard v.value != nil else { return out }
        add(.timeZoneUncertain, if: !v.isTimeZoneCertain)

        if v.signal == .sleepRegularity {
            // The nights it is made of, not the day it belongs to: that one may have no night.
            let last = v.day.advanced(by: 1)
            let nights = baselines.reference(.sleepDuration, before: last, days: baselines.parameters.daily.regularityNights)
            func isCommon(_ test: (DailyValue) -> Bool) -> Bool { Self.isShare(nights.count(where: test), of: nights.count, p) }
            add(.limitedRegularNights, if: v.used < p.regularNights)
            add(.noSleepStages, if: isCommon { $0.hasSleepStages == false })
            add(.watchFallback, if: isCommon(\.watch.isFallback))
            add(.watchAmbiguous, if: isCommon(\.watch.isAmbiguous))
            add(.sourceUncertain, if: isCommon { $0.maker == nil })
            return out
        }
        add(.watchFallback, if: v.watch.isFallback)
        add(.watchAmbiguous, if: v.watch.isAmbiguous)
        add(.sourceUncertain, if: v.maker == nil)
        add(.noSleepStages, if: v.hasSleepStages == false)
        if v.signal == .overnightHRV {
            add(.fewHRVReadings, v.used, p.hrvReadings)
            add(.manyHRVExclusions, if: v.excluded > v.used)
        } else if v.signal == .sleepingHeartRate {
            add(.fewSleepingHeartRateReadings, v.used, p.heartRateReadings)
            add(.limitedSleepingHeartRateCoverage, v.coveredQuarters ?? 0, p.coveredQuarters)
        }
        return out
    }

    // MARK: The comparison

    private static func confidence(_ b: Baseline, _ baselines: Baselines, _ p: AssessmentParameters) -> [Assessment.Finding] {
        let unavailable = (b.comparison?.zScore ?? b.month.median).reasons
        guard unavailable.isEmpty else { return unavailable.map { .init(reason: .unavailable($0), level: .unknown) } }
        var out: [Assessment.Finding] = []
        func add(_ w: AssessmentReason.Weakness, _ level: ConfidenceTier = .medium, if applies: Bool) {
            if applies { out.append(.init(reason: .weakness(w), level: level)) }
        }
        add(.earlyBaseline, if: b.maturity.tier <= .l2)
        add(.limitedReference, if: b.month.used < p.referenceValues)
        add(.iqrFallback, if: b.comparison?.spread?.method == .iqr)
        // Days that are gone altogether count too. Rebuilt history has the incomplete ones among those used.
        let gone = b.month.incomplete + b.month.lost
        let all = b.month.used + b.month.lost + (baselines.daily.mode == .asKnown ? b.month.incomplete : 0)
        add(.incompleteReference, isShare(gone, of: all, p) ? .low : .medium, if: gone > 0)

        // Regularity has no value of its own to compare. Its nights reach back 13 days more than the median.
        let isMedian = b.comparison == nil
        let before = isMedian ? baselines.reference(.sleepDuration, before: b.day, days: 29 + baselines.parameters.daily.regularityNights)
            : baselines.reference(b.signal, before: b.day, days: 30)
        add(.watchAmbiguous, if: isShare(before.count(where: \.watch.isAmbiguous), of: before.count, p))
        add(.timeZoneUncertain, if: isShare(before.count { !$0.isTimeZoneCertain }, of: before.count, p))

        // Every step from one value to the next, also across missing days, and the step to this day.
        let offsets = (before + (isMedian ? [] : [b.observation])).compactMap(\.utcOffset)
        add(.timeZoneChange, if: zip(offsets, offsets.dropFirst()).contains { abs($0 - $1) >= p.timeZoneChange })

        let makers = before.compactMap(\.maker), current = isMedian ? makers.last : b.observation.maker
        add(.sourceUncertain, if: current == nil || isShare(before.count - makers.count, of: before.count, p))
        let isMixed = Set(makers + (current.map { [$0] } ?? [])).count > 1
        let isRare = current.map { key in makers.count { $0 == key } < p.sameWatchValues } ?? false
        add(.deviceChange, isRare ? .low : .medium, if: isMixed)
        return out
    }

    private static func isShare(_ part: Int, of all: Int, _ p: AssessmentParameters) -> Bool {
        part > 0 && Double(part) >= Double(all) * p.share - 1e-9
    }
}
