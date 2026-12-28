import Foundation

public enum ContextBucket: String, Codable, CaseIterable, Sendable {
    case overnightSleep, postWake, morningSedentary, afternoonSedentary, eveningSedentary, postWorkoutRecovery
}

public enum QualityFlag: String, Codable, CaseIterable, Sendable {
    case postWorkoutWindow = "post_workout_window"
    case activeBreathing = "active_breathing_artifact"
    case potentialConfounder = "mindful_session_overlap"
    case artifactSuspect = "artifact_suspect"
}

public struct ClassifiedHRV: Hashable, Sendable {
    public var id: UUID
    public var time: Date
    public var sdnn: Double
    public var context: ContextBucket?
    public var flags: Set<QualityFlag>
    public var day: LocalDay
    public var clockHour: Double
    public var hoursSinceWake: Double?
    public var hoursSinceOnset: Double?
    public var isAsleep: Bool
    public var sedentaryHR: Double?
    public var concurrentHR: Double?
    public var minutesSinceWorkout: Double?

    public var lnSDNN: Double { log(sdnn) }
    /// Passed every exclusion rule, so it may enter a resting baseline.
    public var isValid: Bool { flags.isEmpty && sdnn > 0 }
}

/// Workout intervals with a fast "last one before t" lookup.
struct WorkoutIndex: Sendable {
    let active: IntervalSet
    init(_ workouts: [WorkoutRecord]) { active = IntervalSet(workouts.map { .init($0.start, $0.end) }) }

    /// 0 while a workout is running, minutes since the last one otherwise.
    func minutesSince(_ t: Date) -> Double? {
        let i = active.spans.partitionIndex { $0.start > t }
        guard i > 0 else { return nil }
        return max(0, t.timeIntervalSince(active.spans[i - 1].end)) / 60
    }
}

/// Resting windows. Rules: docs/algorithms/data-audit.md.
struct SedentaryEvaluator: Sendable {
    let steps: [QuantitySample]
    let heartRate: [QuantitySample]
    let workouts: WorkoutIndex
    let p: AuditParameters
    private let longestStepRecord: TimeInterval

    init(steps: [QuantitySample], heartRate: [QuantitySample], workouts: WorkoutIndex, parameters: AuditParameters) {
        self.steps = steps
        self.heartRate = heartRate
        self.workouts = workouts
        p = parameters
        longestStepRecord = steps.reduce(0) { max($0, $1.end.timeIntervalSince($1.start)) }
    }

    func stepsBefore(_ t: Date) -> Double {
        let from = t.addingTimeInterval(-p.sedentaryWindowMinutes * 60)
        var i = steps.partitionIndex { $0.start >= from.addingTimeInterval(-longestStepRecord) }
        var total = 0.0
        while i < steps.count, steps[i].start <= t {
            let s = steps[i], length = s.end.timeIntervalSince(s.start)
            if length <= 0 {
                if s.start >= from { total += s.value }
            } else {
                // A record that only partly overlaps contributes proportionally.
                let shared = min(s.end, t).timeIntervalSince(max(s.start, from))
                if shared > 0 { total += s.value * shared / length }
            }
            i += 1
        }
        return total
    }

    func heartRates(from: Date, to: Date) -> [Double] {
        var i = heartRate.partitionIndex { $0.start >= from }, out: [Double] = []
        while i < heartRate.count, heartRate[i].start <= to { out.append(heartRate[i].value); i += 1 }
        return out
    }

    func recentHR(_ t: Date) -> [Double] {
        heartRates(from: t.addingTimeInterval(-p.sedentaryWindowMinutes * 60), to: t)
    }

    /// Low movement. False when there is no step data at all, because stillness cannot be confirmed.
    func isInactive(_ t: Date) -> Bool { !steps.isEmpty && stepsBefore(t) <= p.sedentaryMaxSteps }

    /// Median HR of a valid sedentary window ending at `t`; nil when any predicate fails.
    func sedentaryHR(_ t: Date) -> Double? {
        guard isInactive(t) else { return nil }
        if let m = workouts.minutesSince(t), m < p.sedentaryWorkoutGapMinutes { return nil }
        let hr = recentHR(t)
        return hr.count >= p.sedentaryMinHeartRates ? Stats.median(hr) : nil
    }
}

/// Deduplicated inputs plus every derived coordinate the audit needs.
public struct PreparedData: Sendable {
    public let snapshot: HealthSnapshot
    public let parameters: AuditParameters
    public let zones: ZoneTimeline
    public let priority: SourcePriority
    public let quantities: [MetricType: [QuantitySample]]
    public let sleepSegments: [SleepSegment]
    public let sleep: SleepTimeline
    public let hrv: [ClassifiedHRV]
    let sedentary: SedentaryEvaluator

    public init(snapshot: HealthSnapshot, parameters: AuditParameters = .init()) {
        self.snapshot = snapshot
        self.parameters = parameters
        let zones = ZoneTimeline(snapshot: snapshot)
        let priority = SourcePriority(snapshot: snapshot, designated: parameters.primaryWatchKey)
        var q = Dictionary(grouping: snapshot.quantities, by: \.metric)
        for (metric, samples) in q {
            switch metric {
            case .stepCount:
                q[metric] = Deduplicator.intervals(samples, priority: priority, overlap: parameters.intervalDedupOverlap)
            case .restingHeartRate:
                q[metric] = Deduplicator.restingHeartRate(samples, priority: priority, zones: zones)
            case .wristTemperature:
                q[metric] = Deduplicator.intervals(samples, priority: priority, overlap: parameters.intervalDedupOverlap)
            default:
                q[metric] = Deduplicator.instants(samples, priority: priority, toleranceSeconds: parameters.instantDedupSeconds)
            }
        }
        let segments = Deduplicator.sleep(snapshot.sleep, priority: priority, overlap: parameters.intervalDedupOverlap)
        let sleep = SleepTimeline(segments: segments, zones: zones, parameters: parameters)
        let workouts = WorkoutIndex(snapshot.workouts)
        let sedentary = SedentaryEvaluator(steps: q[.stepCount] ?? [], heartRate: q[.heartRate] ?? [],
                                           workouts: workouts, parameters: parameters)
        self.zones = zones
        self.priority = priority
        quantities = q
        sleepSegments = segments
        self.sleep = sleep
        self.sedentary = sedentary
        hrv = Self.classify(q[.hrvSDNN] ?? [], mindful: snapshot.mindful, zones: zones, sleep: sleep,
                            workouts: workouts, sedentary: sedentary, p: parameters)
    }

    private static func classify(_ samples: [QuantitySample], mindful: [MindfulRecord], zones: ZoneTimeline,
                                 sleep: SleepTimeline, workouts: WorkoutIndex, sedentary: SedentaryEvaluator,
                                 p: AuditParameters) -> [ClassifiedHRV] {
        let paced = IntervalSet(mindful.filter(\.isConfirmedPacedBreathing).map { .init($0.start, $0.end) })
        let unconfirmed = IntervalSet(mindful.filter { !$0.isConfirmedPacedBreathing }.map { .init($0.start, $0.end) })

        var out = samples.map { s -> ClassifiedHRV in
            let t = s.start
            let position = sleep.position(at: t)
            let clock = zones.clockHour(t)
            let since = workouts.minutesSince(t)
            let isPostWorkout = since.map { $0 < p.workoutExclusionMinutes } ?? false
            let isAsleep = position?.isInMainSleep ?? false
            let sedentaryHR = isAsleep ? nil : sedentary.sedentaryHR(t)

            var flags: Set<QualityFlag> = []
            if isPostWorkout { flags.insert(.postWorkoutWindow) }
            // HRV samples span about a minute; an instant still counts as overlapping.
            let end = max(s.end, t.addingTimeInterval(1))
            if paced.overlap(t, end) > 0 { flags.insert(.activeBreathing) }
            if unconfirmed.overlap(t, end) > 0 { flags.insert(.potentialConfounder) }
            if s.value < p.minSDNN || s.value > p.maxSDNN { flags.insert(.artifactSuspect) }

            var context: ContextBucket?
            if isPostWorkout {
                context = .postWorkoutRecovery
            } else if isAsleep {
                context = .overnightSleep
            } else if let position, let sinceWake = position.sinceWake, !position.isNapping {
                if sinceWake <= 3600 {
                    if sedentary.isInactive(t) { context = .postWake }
                } else if sedentaryHR != nil {
                    if zones.day(t) > position.day || clock >= 17 {
                        context = .eveningSedentary
                    } else {
                        context = clock < 12 ? .morningSedentary : .afternoonSedentary
                    }
                }
            }
            return ClassifiedHRV(
                id: s.id, time: t, sdnn: s.value, context: context, flags: flags, day: position?.day ?? zones.day(t),
                clockHour: clock, hoursSinceWake: position?.sinceWake.map { $0 / 3600 },
                hoursSinceOnset: position.map { $0.sinceOnset / 3600 }, isAsleep: isAsleep,
                sedentaryHR: sedentaryHR, concurrentHR: sedentaryHR ?? Stats.median(sedentary.recentHR(t)),
                minutesSinceWorkout: since)
        }

        // Upper-tail spikes need the context's own distribution, so this is a second pass.
        for context in ContextBucket.allCases where context != .postWorkoutRecovery {
            let members = out.indices.filter { out[$0].context == context && out[$0].isValid }
            guard let scale = RobustScale(members.map { out[$0].lnSDNN }, fallback: p.dispersionFallback) else { continue }
            let medianHR = Stats.median(members.compactMap { out[$0].concurrentHR })
            for i in members where scale.z(out[i].lnSDNN) > p.upperSpikeZ {
                // A real spike comes with a low heart rate. Without one it stays suspect.
                if let hr = out[i].concurrentHR, let medianHR, hr <= medianHR { continue }
                out[i].flags.insert(.artifactSuspect)
            }
        }
        return out
    }
}
