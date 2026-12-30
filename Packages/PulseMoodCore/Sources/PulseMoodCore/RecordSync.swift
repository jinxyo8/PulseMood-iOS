import Foundation

/// Where changes come from: HealthKit in the app, made-up data in tests.
public protocol ChangeSource: Sendable {
    /// What was added and deleted since `anchor`, at most `limit` items. An empty batch means "nothing new".
    func changes(_ metric: MetricType, after anchor: Data?, from start: Date, limit: Int) async throws -> ChangeBatch
    /// Identifiers of everything readable that starts in this period.
    func identifiers(_ metric: MetricType, from start: Date, to end: Date) async throws -> Set<UUID>
    /// Whether anything at all of this type can be read.
    func hasAny(_ metric: MetricType, from start: Date) async throws -> Bool
    /// Earliest date the user shares, for types with limited access. Nil when this can't be found out.
    func readableFrom() async throws -> [MetricType: Date]?
}

public struct ChangeBatch: Sendable {
    public var inserted: [HealthRecord]
    public var deleted: Set<UUID>
    public var anchor: Data
    /// Counts items the app has no use for too, so a batch of only those doesn't end the sync.
    public var isEmpty: Bool

    public init(inserted: [HealthRecord], deleted: Set<UUID>, anchor: Data, isEmpty: Bool? = nil) {
        self.inserted = inserted
        self.deleted = deleted
        self.anchor = anchor
        self.isEmpty = isEmpty ?? (inserted.isEmpty && deleted.isEmpty)
    }
}

/// How far the record of one type has got.
public struct RecordState: Codable, Hashable, Sendable {
    public var metric: MetricType
    public var anchor: Data?
    /// Last successful comparison with the full list. The first import counts as one.
    public var lastFullCheck: Date?
    /// Set when only recent history is shared. Older records are kept but not used.
    public var readableFrom: Date?
    /// Set while nothing of this type can be read. Its records are kept but not used.
    public var unavailableSince: Date?

    public init(metric: MetricType) { self.metric = metric }

    /// Whether new results may use a record that starts at `date`.
    public func allows(_ date: Date) -> Bool { unavailableSince == nil && date >= readableFrom ?? .distantPast }
}

public struct RecordInfo: Codable, Hashable, Sendable {
    public var startedAt: Date
    /// Start of the first import. It stays fixed, because an anchor only fits the query it came from.
    public var historyStart: Date
    public var lastSync: Date?

    public init(startedAt: Date, historyStart: Date? = nil, lastSync: Date? = nil) {
        self.startedAt = startedAt
        self.historyStart = historyStart ?? startedAt.addingTimeInterval(-365 * 86_400)
        self.lastSync = lastSync
    }
}

/// Everything one step changes. Storage saves all of it or none of it.
public struct RecordCommit: Sendable {
    public var state: RecordState
    public var inserted: [HealthRecord] = []
    /// Also kept until the saved report has been cleaned, so a crash in between can't bring them back.
    public var deleted: Set<UUID> = []

    public init(state: RecordState, inserted: [HealthRecord] = [], deleted: Set<UUID> = []) {
        self.state = state
        self.inserted = inserted
        self.deleted = deleted
    }
}

public enum RecordError: Error, Hashable, Sendable {
    /// The saved position can't be used any more. The type is read again from the start.
    case unusableAnchor
    /// The record was deleted while this sync was running, so its results must not be stored.
    case superseded
}

public protocol RecordStorage: Sendable {
    /// Nil until the user has agreed to keep a record, and again after deleting it.
    func info() async throws -> RecordInfo?
    /// Changes when the record is deleted. A commit with an older one is refused.
    func session() async -> UUID
    func state(of metric: MetricType) async throws -> RecordState
    func hasRecords(_ metric: MetricType) async throws -> Bool
    func identifiers(_ metric: MetricType, from start: Date, to end: Date) async throws -> Set<UUID>
    func commit(_ commit: RecordCommit, observedAt: Date, zone: TimeZone, session: UUID) async throws
    func finishSync(at date: Date, session: UUID) async throws
}

/// Brings the on-device record up to date, one type at a time. Stopping anywhere is safe: the next
/// run continues after the last saved batch. Rules: docs/decisions/ADR-0004.
public struct RecordSync<Source: ChangeSource, Storage: RecordStorage>: Sendable {
    /// Provisional. Deletion notices are temporary, so they alone aren't enough.
    public static var fullCheckInterval: TimeInterval { 7 * 86_400 }

    let source: Source
    let storage: Storage
    var batchSize = 2000
    var now: @Sendable () -> Date = { .now }
    var zone: @Sendable () -> TimeZone = { .current }
    private var willDelete: @Sendable (Set<UUID>) async throws -> Void = { _ in }
    private var willChangeAccess: @Sendable (MetricType) async throws -> Void = { _ in }

    public init(source: Source, storage: Storage) {
        self.source = source
        self.storage = storage
    }

    /// One type that can't be read doesn't stop the others. The first error is thrown at the end.
    /// `willDelete` runs before a deletion is stored, so nothing made from those readings is shared meanwhile.
    /// `willChangeAccess` runs before it is stored that more or less of a type can be used.
    /// If one of them throws, that isn't stored, and the next run tries again.
    /// Cancelling stops it before the next save, also when an answer from Health arrives afterwards.
    public func run(progress: @Sendable (MetricType) async -> Void = { _ in },
                    willDelete: @escaping @Sendable (Set<UUID>) async throws -> Void = { _ in },
                    willChangeAccess: @escaping @Sendable (MetricType) async throws -> Void = { _ in }) async throws {
        var step = self
        (step.willDelete, step.willChangeAccess) = (willDelete, willChangeAccess)
        try await step.updateAll(progress)
    }

    private func updateAll(_ progress: @Sendable (MetricType) async -> Void) async throws {
        // Taken first: a deletion after this point makes every commit below fail.
        let session = await storage.session()
        guard let info = try await storage.info() else { return }
        let readable = try await source.readableFrom()
        var failure: (any Error)?
        for metric in MetricType.allCases {
            try Task.checkCancellation()
            await progress(metric)
            do {
                try await sync(metric, info: info, readable: readable, session: session)
            } catch let error as CancellationError {
                throw error
            } catch RecordError.superseded {
                throw RecordError.superseded
            } catch {
                failure = failure ?? error
            }
        }
        if let failure { throw failure }
        try Task.checkCancellation()
        try await storage.finishSync(at: now(), session: session)
    }

    private func sync(_ metric: MetricType, info: RecordInfo, readable: [MetricType: Date]?, session: UUID) async throws {
        var state = try await storage.state(of: metric)
        let saved = state
        let hadRecords = try await storage.hasRecords(metric)
        let isFirstImport = state.anchor == nil && !hadRecords

        if let readable {
            // More history is shared than before. The old position says nothing about it.
            if let old = state.readableFrom, readable[metric] ?? .distantPast < old { state.restart() }
            state.readableFrom = readable[metric]
        }
        if state != saved { try await save(state, session) }
        try await drain(&state, info: info, session: session)

        if try await source.hasAny(metric, from: info.historyStart) {
            if state.unavailableSince != nil {
                state.unavailableSince = nil
                state.restart()
                try await drain(&state, info: info, session: session)
            }
        } else {
            // Deleted elsewhere or access turned off: HealthKit doesn't say which, so nothing is removed.
            let gone = try await storage.hasRecords(metric)
            let since = gone ? state.unavailableSince ?? now() : nil
            if since != state.unavailableSince {
                state.unavailableSince = since
                try await save(state, session)
            }
            return
        }

        if isFirstImport {
            state.lastFullCheck = now()
            try await save(state, session)
        } else if state.lastFullCheck.map({ now().timeIntervalSince($0) >= Self.fullCheckInterval }) ?? true {
            try await compare(&state, info: info, readable: readable, session: session)
        }
    }

    private func save(_ state: RecordState, _ session: UUID) async throws {
        try await store(RecordCommit(state: state), session)
    }

    /// Every write goes through here.
    private func store(_ commit: RecordCommit, _ session: UUID) async throws {
        try Task.checkCancellation()
        if !commit.deleted.isEmpty {
            try await willDelete(commit.deleted)
            try Task.checkCancellation()
        }
        let state = commit.state, before = try await storage.state(of: state.metric)
        if (state.readableFrom, state.unavailableSince) != (before.readableFrom, before.unavailableSince) {
            try await willChangeAccess(state.metric)
            try Task.checkCancellation()
        }
        try await storage.commit(commit, observedAt: now(), zone: zone(), session: session)
    }

    /// Stores batch after batch, each together with the position it reached.
    private func drain(_ state: inout RecordState, info: RecordInfo, session: UUID) async throws {
        while true {
            try Task.checkCancellation()
            let batch: ChangeBatch
            do {
                batch = try await source.changes(state.metric, after: state.anchor, from: info.historyStart, limit: batchSize)
            } catch RecordError.unusableAnchor where state.anchor != nil {
                state.restart()
                continue
            }
            let moved = batch.anchor != state.anchor
            guard moved || !batch.isEmpty else { return }
            state.anchor = batch.anchor
            try await store(RecordCommit(state: state, inserted: batch.inserted, deleted: batch.deleted), session)
            if batch.isEmpty || !moved { return }
        }
    }

    /// Finds records that Health no longer has, but only where the app is sure it could see them.
    /// Nothing is removed until the whole list has been read.
    private func compare(_ state: inout RecordState, info: RecordInfo, readable: [MetricType: Date]?,
                         session: UUID) async throws {
        let metric = state.metric, end = now()
        var missing: Set<UUID> = [], listed = 0
        var from = max(info.historyStart, state.readableFrom ?? .distantPast)
        while from < end {
            try Task.checkCancellation()
            let to = min(end, from.addingTimeInterval(30 * 86_400))
            let inHealth = try await source.identifiers(metric, from: from, to: to)
            // Without a known limit, a gap before or among the first readable records may only be
            // missing access, so comparing starts one step after them.
            if readable != nil || listed > 0 {
                missing.formUnion(try await storage.identifiers(metric, from: from, to: to).subtracting(inHealth))
            }
            listed += inHealth.count
            from = to
        }
        // Access may have changed while the list was being read.
        guard listed > 0, try await source.hasAny(metric, from: info.historyStart),
              try await source.readableFrom()?[metric] == readable?[metric] else { return }
        state.lastFullCheck = now()
        try await store(RecordCommit(state: state, deleted: missing), session)
    }
}

extension RecordState {
    /// Reads the type again from the start and then compares it. Known records keep their first time.
    mutating func restart() {
        anchor = nil
        lastFullCheck = nil
    }
}

/// A setting or event that changes results, noted with the time it took effect. Notes are only ever added.
public struct SettingChange: Codable, Hashable, Sendable {
    public enum Name: String, Codable, CaseIterable, Sendable {
        /// The watch results really used, as `WatchInUse.note`.
        case mainWatch
        /// What the user asked for, as `WatchChoice.note`. No note means automatic.
        case mainWatchChoice
        case parameterVersion, timeZone
        /// Noted once, when the first import is complete. No results before that.
        case firstImport
    }
    public var name: Name
    public var value: String
    public var date: Date

    public init(name: Name, value: String, date: Date) {
        self.name = name
        self.value = value
        self.date = date
    }

    /// What of `made` still has to be noted, each with its own time. One that changes nothing, or is already there, is left out.
    public static func missing(from log: [SettingChange], of made: [SettingChange]) -> [SettingChange] {
        made.reduce(into: []) { out, change in
            // Saved before, but the app didn't hear back.
            if log.contains(change) { return }
            let latest = out.last { $0.name == change.name } ?? log.last { $0.name == change.name }
            if latest?.value != change.value { out.append(change) }
        }
    }

    public static func value(of name: Name, asOf date: Date, in log: [SettingChange]) -> String? {
        log.last { $0.name == name && $0.date <= date }?.value
    }
}

/// Who picks the main watch. Kept apart from the watch in use, which differs when the chosen one has no data.
public enum WatchChoice: Hashable, Sendable {
    case automatic
    /// Key of a source. Two watches of the same model can share one.
    case chosen(String)

    private static let automaticNote = "automatic"

    /// Notes from before this was recorded don't say who chose, so they count as automatic.
    public init(note: String?) {
        self = note.flatMap { $0 == Self.automaticNote ? nil : .chosen($0) } ?? .automatic
    }

    /// The choice in force at `date`. A later one never reaches back.
    public init(asOf date: Date, in log: [SettingChange]) {
        self.init(note: SettingChange.value(of: .mainWatchChoice, asOf: date, in: log))
    }

    public var note: String { key ?? Self.automaticNote }
    public var key: String? { if case .chosen(let key) = self { key } else { nil } }
}

/// The watch results used at a moment.
public enum WatchInUse: Hashable, Sendable {
    /// Before the first note.
    case unknown
    /// No Apple Watch had data.
    case noWatch
    case watch(String)

    private static let noWatchNote = "none"

    /// For a report that was made. A read that brings nothing back makes none, so it changes nothing here.
    public init(_ report: AuditReport) { self = report.mainWatch.map { .watch($0.key) } ?? .noWatch }

    public init(asOf date: Date, in log: [SettingChange]) {
        self = switch SettingChange.value(of: .mainWatch, asOf: date, in: log) {
        case nil: .unknown
        case Self.noWatchNote: .noWatch
        case let key?: .watch(key)
        }
    }

    /// Nil when there is nothing to note.
    public var note: String? {
        switch self {
        case .unknown: nil
        case .noWatch: Self.noWatchNote
        case .watch(let key): key
        }
    }
}

/// Choices made but not saved in the record yet, oldest first. A failed save loses none of them.
public struct UnsavedChoices: Hashable, Sendable {
    public private(set) var changes: [SettingChange] = []

    public init() {}
    public var isEmpty: Bool { changes.isEmpty }
    public mutating func add(_ choice: WatchChoice, at date: Date) {
        changes.append(SettingChange(name: .mainWatchChoice, value: choice.note, date: date))
    }
    /// Keeps those made while the others were being saved.
    public mutating func remove(_ saved: [SettingChange]) { changes.removeAll { saved.contains($0) } }
}

/// The time zone when the record started, for readings that come without one.
public struct StartingZone: Hashable, Sendable {
    public var identifier: String
    /// False if it was noted later than that, as in records made before it was saved at the start.
    public var isCertain: Bool

    /// Never the iPhone's zone of today. Without any note it is UTC, marked as uncertain.
    public init(startedAt: Date, log: [SettingChange]) {
        let first = log.first { $0.name == .timeZone }
        identifier = first?.value ?? "UTC"
        isCertain = first.map { $0.date <= startedAt } ?? false
    }
}
