import Foundation

/// The one report kept on disk: a frozen snapshot, when it was read, and what later reads did.
/// Old and new readings are never mixed. A good read replaces the snapshot whole; a failed one
/// leaves it alone and is only noted.
public struct SavedAudit: Codable, Sendable {
    public struct FailedAttempt: Codable, Hashable, Sendable {
        /// `noData` says only that nothing came back. HealthKit doesn't say why.
        public enum Outcome: String, Codable, Sendable { case noData, error }
        public var date: Date
        public var outcome: Outcome

        public init(date: Date, outcome: Outcome) {
            self.date = date
            self.outcome = outcome
        }
    }

    public private(set) var snapshot: HealthSnapshot
    public private(set) var readAt: Date
    /// Set while the newest attempt brought nothing back, so the report on screen is an older one.
    public private(set) var failedAttempt: FailedAttempt?
    /// Newest record ever read per type. It never moves back, so neither several partial reads in a
    /// row nor one that returned only older records can hide a loss.
    private var lastRecord: [MetricType: Date]

    /// Starts a new report. `previous` is used only to notice types that have disappeared.
    public init(_ snapshot: HealthSnapshot, readAt: Date, after previous: SavedAudit? = nil) {
        self.snapshot = snapshot
        self.readAt = readAt
        lastRecord = (previous?.lastRecord ?? [:]).merging(snapshot.newestRecords) { max($0, $1) }
    }

    /// Types that earlier reads found inside this report's period and this one didn't.
    /// A type last recorded before the period starts isn't counted.
    public var noLongerReadable: [MetricType] {
        let present = snapshot.newestRecords
        return MetricType.allCases.filter { metric in
            guard present[metric] == nil, let last = lastRecord[metric] else { return false }
            return last >= snapshot.windowStart
        }
    }

    /// What a shared copy says about its own age.
    public var readStatus: AuditReport.ReadStatus { .init(readAt: readAt, failedAttempt: failedAttempt) }

    public mutating func noteFailedAttempt(_ outcome: FailedAttempt.Outcome, at date: Date) {
        failedAttempt = FailedAttempt(date: date, outcome: outcome)
    }

    /// Takes out readings that were deleted in Health. Returns false when none of them were here.
    /// A type whose last reading was deleted isn't reported as "no longer readable": the reason is known.
    @discardableResult
    public mutating func remove(_ ids: Set<UUID>) -> Bool {
        let before = snapshot.newestRecords, count = snapshot.recordCount
        snapshot.quantities.removeAll { ids.contains($0.id) }
        snapshot.sleep.removeAll { ids.contains($0.id) }
        snapshot.workouts.removeAll { ids.contains($0.id) }
        snapshot.mindful.removeAll { ids.contains($0.id) }
        guard snapshot.recordCount != count else { return false }
        let after = snapshot.newestRecords
        for (metric, newest) in before where after[metric] != newest { lastRecord[metric] = after[metric] }
        return true
    }

    public func encoded() throws -> Data { try JSONEncoder().encode(self) }

    /// Version 0.1 saved only the snapshot. Its file date stands in for the read time.
    public static func decode(_ data: Data, fileDate: Date) throws -> SavedAudit {
        do {
            return try JSONDecoder().decode(SavedAudit.self, from: data)
        } catch {
            guard let snapshot = try? JSONDecoder().decode(HealthSnapshot.self, from: data) else { throw error }
            return SavedAudit(snapshot, readAt: fileDate)
        }
    }
}

extension HealthSnapshot {
    var recordCount: Int { quantities.count + sleep.count + workouts.count + mindful.count }

    /// The newest record of each type that has any.
    var newestRecords: [MetricType: Date] {
        var out: [MetricType: Date] = [:]
        func add(_ metric: MetricType, _ date: Date) { out[metric] = max(out[metric] ?? date, date) }
        quantities.forEach { add($0.metric, $0.end) }
        sleep.forEach { add(.sleepAnalysis, $0.end) }
        workouts.forEach { add(.workouts, $0.end) }
        mindful.forEach { add(.mindfulSession, $0.end) }
        return out
    }
}
