import Foundation

/// One item from Health of any type, flat so that it fits one row of storage.
public struct HealthRecord: Codable, Hashable, Sendable {
    public var id: UUID
    public var metric: MetricType
    public var start: Date
    public var end: Date
    public var source: SampleSource
    public var timeZoneId: String?
    /// Only for numeric readings.
    public var value: Double?
    /// Sleep stage, kind of workout, or `pacedBreathing` for a mindful session PulseMood logged.
    public var detail: String?

    public init(id: UUID, metric: MetricType, start: Date, end: Date, source: SampleSource,
                timeZoneId: String? = nil, value: Double? = nil, detail: String? = nil) {
        self.id = id
        self.metric = metric
        self.start = start
        self.end = end
        self.source = source
        self.timeZoneId = timeZoneId
        self.value = value
        self.detail = detail
    }

    public init(_ s: QuantitySample) {
        self.init(id: s.id, metric: s.metric, start: s.start, end: s.end, source: s.source,
                  timeZoneId: s.timeZoneId, value: s.value)
    }

    public init(_ s: SleepSegment) {
        self.init(id: s.id, metric: .sleepAnalysis, start: s.start, end: s.end, source: s.source,
                  timeZoneId: s.timeZoneId, detail: s.stage.rawValue)
    }

    public init(_ s: WorkoutRecord) {
        self.init(id: s.id, metric: .workouts, start: s.start, end: s.end, source: s.source, detail: s.activity)
    }

    public init(_ s: MindfulRecord) {
        self.init(id: s.id, metric: .mindfulSession, start: s.start, end: s.end, source: s.source,
                  detail: s.isConfirmedPacedBreathing ? Self.pacedBreathing : nil)
    }

    private static let pacedBreathing = "pacedBreathing"

    public var quantity: QuantitySample? {
        value.map { QuantitySample(id: id, metric: metric, value: $0, start: start, end: end,
                                   source: source, timeZoneId: timeZoneId) }
    }

    public var sleep: SleepSegment? {
        guard metric == .sleepAnalysis, let stage = detail.flatMap(SleepStage.init) else { return nil }
        return SleepSegment(id: id, stage: stage, start: start, end: end, source: source, timeZoneId: timeZoneId)
    }

    public var workout: WorkoutRecord? {
        guard metric == .workouts, let detail else { return nil }
        return WorkoutRecord(id: id, activity: detail, start: start, end: end, source: source)
    }

    public var mindful: MindfulRecord? {
        guard metric == .mindfulSession else { return nil }
        return MindfulRecord(id: id, start: start, end: end, source: source,
                             isConfirmedPacedBreathing: detail == Self.pacedBreathing)
    }

    static func order(_ a: Self, _ b: Self) -> Bool {
        if a.start != b.start { return a.start < b.start }
        if a.end != b.end { return a.end < b.end }
        return a.id.uuidString < b.id.uuidString
    }
}

extension HealthSnapshot {
    /// Everything in the snapshot as flat records.
    public var records: [HealthRecord] {
        quantities.map(HealthRecord.init) + sleep.map(HealthRecord.init)
            + workouts.map(HealthRecord.init) + mindful.map(HealthRecord.init)
    }
}
