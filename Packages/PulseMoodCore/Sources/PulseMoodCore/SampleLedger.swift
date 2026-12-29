import Foundation

/// The rules for applying HealthKit changes, held in memory. The storage on the iPhone uses the
/// same `change` and `status` functions, so both behave alike.
public struct SampleLedger: Sendable {
    public struct Entry: Hashable, Sendable {
        public var record: HealthRecord
        /// When the app first stored the record. Never the time it was measured.
        public var firstObservedAt: Date

        public init(record: HealthRecord, firstObservedAt: Date) {
            self.record = record
            self.firstObservedAt = firstObservedAt
        }
    }

    /// What remains after a deletion: no value, no identifier, only the day of the gap.
    public struct Tombstone: Codable, Hashable, Sendable {
        public var metric: MetricType
        public var day: LocalDay
        public var firstObservedAt: Date
        public var deletedAt: Date

        public init(metric: MetricType, day: LocalDay, firstObservedAt: Date, deletedAt: Date) {
            self.metric = metric
            self.day = day
            self.firstObservedAt = firstObservedAt
            self.deletedAt = deletedAt
        }
    }

    public enum ReplayStatus: Hashable, Sendable {
        case complete
        case incomplete(reason: String)
    }

    /// What one batch does to the records already there.
    public struct Change: Hashable, Sendable {
        public var added: [Entry] = []
        public var removed: Set<UUID> = []
        public var tombstones: [Tombstone] = []
    }

    /// `existing` holds the stored entries among the batch's identifiers. A record that is already
    /// there keeps its first time. One deleted in the same batch is never added.
    public static func change(inserted: [HealthRecord], deleted: Set<UUID>, existing: [UUID: Entry],
                              observedAt: Date, zone: TimeZone) -> Change {
        var out = Change(), seen: Set<UUID> = []
        for record in inserted where existing[record.id] == nil && !deleted.contains(record.id) {
            if seen.insert(record.id).inserted { out.added.append(Entry(record: record, firstObservedAt: observedAt)) }
        }
        for id in deleted {
            guard let entry = existing[id] else { continue }
            out.removed.insert(id)
            out.tombstones.append(.init(metric: entry.record.metric, day: day(entry.record, zone),
                                        firstObservedAt: entry.firstObservedAt, deletedAt: observedAt))
        }
        return out
    }

    /// A record deleted after `time`, and already known by then, was visible and can't be shown any more.
    public static func status(asOf time: Date, days: ClosedRange<LocalDay>, tombstones: [Tombstone]) -> ReplayStatus {
        let hasGap = tombstones.contains { days.contains($0.day) && $0.firstObservedAt <= time && $0.deletedAt > time }
        return hasGap ? .incomplete(reason: "incomplete_replay (data purged)") : .complete
    }

    /// Prefers the zone recorded with the item, so a trip doesn't move a gap to another day.
    public static func day(_ record: HealthRecord, _ zone: TimeZone) -> LocalDay {
        LocalDay(record.start, in: record.timeZoneId.flatMap(TimeZone.init(identifier:)) ?? zone)
    }

    public private(set) var entries: [UUID: Entry] = [:]
    public private(set) var tombstones: [Tombstone] = []
    private var derived: [UUID: Set<UUID>] = [:]

    public init() {}

    public var active: [HealthRecord] { entries.values.map(\.record).sorted(by: HealthRecord.order) }
    public var derivedIDs: Set<UUID> { Set(derived.keys) }

    /// Applies one anchored-query result. Repeating the same call changes nothing.
    /// Returns the ids of derived records purged with the deleted samples.
    @discardableResult
    public mutating func apply(inserted: [HealthRecord], deleted: Set<UUID>, observedAt: Date,
                               zone: TimeZone) -> Set<UUID> {
        let change = Self.change(inserted: inserted, deleted: deleted, existing: entries, observedAt: observedAt, zone: zone)
        for entry in change.added { entries[entry.record.id] = entry }
        for id in change.removed { entries[id] = nil }
        tombstones += change.tombstones
        let purged = Set(derived.filter { !$0.value.isDisjoint(with: change.removed) }.keys)
        for id in purged { derived[id] = nil }
        return purged
    }

    /// Links a derived record (baseline, decision) to its inputs so deletions cascade.
    public mutating func recordDerived(_ id: UUID, from inputs: Set<UUID>) { derived[id] = inputs }

    /// Point-in-time view: only what the app had seen by `time`.
    public func replay(asOf time: Date, days: ClosedRange<LocalDay>, zone: TimeZone)
        -> (records: [HealthRecord], status: ReplayStatus) {
        let records = entries.values
            .filter { $0.firstObservedAt <= time && days.contains(Self.day($0.record, zone)) }
            .map(\.record).sorted(by: HealthRecord.order)
        return (records, Self.status(asOf: time, days: days, tombstones: tombstones))
    }
}
