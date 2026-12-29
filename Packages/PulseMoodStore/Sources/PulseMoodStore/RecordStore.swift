import Foundation
import PulseMoodCore
import SQLite3
import SwiftData

/// The record on disk: encrypted while the iPhone is locked, never backed up.
/// It exists only after the user agreed to it, and deleting it removes the folder.
public actor RecordStore: RecordStorage {
    public enum StoreError: Error { case notProtected, notCleaned(Int32) }

    private let folder: URL
    private var open: ModelContainer?
    private var token = UUID()

    public init(folder: URL) { self.folder = folder }

    private var file: URL { folder.appending(path: "record.store") }
    private static let schema = Schema([RecordRow.self, MarkRow.self, StateRow.self, SettingRow.self,
                                        PendingRow.self, InfoRow.self])

    // MARK: Starting and deleting

    /// Starts a record and notes the time zone with it. Does nothing if there is one already.
    public func begin(at date: Date, zone: TimeZone) throws {
        if try info() != nil { return }
        #if os(iOS)
        // New files in the folder get its protection.
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.complete])
        #else
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #endif
        let context = try context(creating: true)!
        let info = RecordInfo(startedAt: date)
        context.insert(InfoRow(startedAt: date, historyStart: info.historyStart))
        context.insert(SettingRow(SettingChange(name: .timeZone, value: zone.identifier, date: date)))
        try save(context)
    }

    /// Removes every file. A sync still running can't store anything afterwards.
    public func deleteAll() throws {
        token = UUID()
        open = nil
        if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
    }

    // MARK: RecordStorage

    public func session() -> UUID { token }

    public func info() throws -> RecordInfo? {
        try infoRow(context()).map { RecordInfo(startedAt: $0.startedAt, historyStart: $0.historyStart, lastSync: $0.lastSync) }
    }

    public func state(of metric: MetricType) throws -> RecordState {
        guard let context = try context() else { return RecordState(metric: metric) }
        return try stateRow(metric, context)?.state(metric) ?? RecordState(metric: metric)
    }

    public func states() throws -> [RecordState] { try MetricType.allCases.map(state(of:)) }

    public func hasRecords(_ metric: MetricType) throws -> Bool {
        guard let context = try context() else { return false }
        let name = metric.rawValue
        var query = FetchDescriptor<RecordRow>(predicate: #Predicate { $0.metric == name })
        query.fetchLimit = 1
        return try !context.fetch(query).isEmpty
    }

    public func identifiers(_ metric: MetricType, from start: Date, to end: Date) throws -> Set<UUID> {
        guard let context = try context() else { return [] }
        let name = metric.rawValue
        var query = FetchDescriptor<RecordRow>(
            predicate: #Predicate { $0.metric == name && $0.start >= start && $0.start < end })
        query.propertiesToFetch = [\.id]
        return Set(try context.fetch(query).map(\.id))
    }

    /// One save, so it is one transaction: records, marks, position and pending clean-up go together.
    public func commit(_ commit: RecordCommit, observedAt: Date, zone: TimeZone, session: UUID) throws {
        let context = try current(session)
        let ids = commit.inserted.map(\.id) + commit.deleted
        var rows: [UUID: RecordRow] = [:]
        if !ids.isEmpty {
            for row in try context.fetch(FetchDescriptor<RecordRow>(predicate: #Predicate { ids.contains($0.id) })) {
                rows[row.id] = row
            }
        }
        let change = SampleLedger.change(inserted: commit.inserted, deleted: commit.deleted,
                                         existing: rows.compactMapValues(\.entry), observedAt: observedAt, zone: zone)
        change.added.forEach { context.insert(RecordRow($0)) }
        change.removed.forEach { id in rows[id].map(context.delete) }
        change.tombstones.forEach { context.insert(MarkRow($0)) }
        if !commit.deleted.isEmpty {
            let known = Set(try context.fetch(FetchDescriptor<PendingRow>()).map(\.id))
            commit.deleted.subtracting(known).forEach { context.insert(PendingRow(id: $0)) }
            try infoRow(context)?.needsCleaning = true
        }
        let metric = commit.state.metric
        if let row = try stateRow(metric, context) {
            row.set(commit.state)
        } else {
            let row = StateRow(metric: metric.rawValue)
            row.set(commit.state)
            context.insert(row)
        }
        try save(context)
    }

    public func finishSync(at date: Date, session: UUID) throws {
        let context = try current(session), info = try infoRow(context), before = info?.lastSync
        info?.lastSync = date
        if try !settingLog().contains(where: { $0.name == .firstImport }) {
            // Records from before this was noted were complete by their last sync, so that time stays.
            context.insert(SettingRow(SettingChange(name: .firstImport, value: "done", date: before ?? date)))
        }
        try save(context)
    }

    // MARK: The saved report

    /// What the saved report must lose before it is shown again.
    public func pendingRemovals() throws -> Set<UUID> {
        guard let context = try context() else { return [] }
        return Set(try context.fetch(FetchDescriptor<PendingRow>()).map(\.id))
    }

    /// Call once the saved report no longer holds these.
    public func finishRemovals(_ ids: Set<UUID>) throws {
        guard !ids.isEmpty, let context = try context() else { return }
        for row in try context.fetch(FetchDescriptor<PendingRow>()) where ids.contains(row.id) { context.delete(row) }
        try save(context)
    }

    /// Takes deleted bytes out of the files. Does nothing if there are none, or if the list above isn't
    /// empty yet. If it can't finish, it throws and the next call tries again.
    public func cleanFiles() throws {
        guard let context = try context(), let info = try infoRow(context), info.needsCleaning,
              try context.fetchCount(FetchDescriptor<PendingRow>()) == 0 else { return }
        try rewrite()
        info.needsCleaning = false
        try save(context)
    }

    // MARK: Settings

    /// Notes the settings that changed since the last note. Writes nothing if the update was cancelled.
    public func note(_ settings: [SettingChange.Name: String], at date: Date) throws {
        try note(settings.map { SettingChange(name: $0.key, value: $0.value, date: date) })
    }

    /// The same for changes made earlier. All of them are saved, or none.
    public func note(_ made: [SettingChange]) throws {
        try Task.checkCancellation()
        guard let context = try context(), try infoRow(context) != nil else { return }
        let changes = SettingChange.missing(from: try settingLog(), of: made)
        guard !changes.isEmpty else { return }
        changes.forEach { context.insert(SettingRow($0)) }
        try save(context)
    }

    public func settingLog() throws -> [SettingChange] {
        guard let context = try context() else { return [] }
        return try context.fetch(FetchDescriptor<SettingRow>(sortBy: [SortDescriptor(\.date)])).compactMap(\.change)
    }

    // MARK: Reading back

    /// What the app knew at `time` about records that start in this period, for use in results.
    /// Records that can't be read in Health any more are left out, and the answer is then incomplete.
    public func replay(_ metric: MetricType, asOf time: Date, from start: Date, to end: Date, zone: TimeZone) throws
        -> (records: [HealthRecord], status: SampleLedger.ReplayStatus) {
        guard let context = try context(), start < end else { return ([], .complete) }
        let name = metric.rawValue
        let rows = try context.fetch(FetchDescriptor<RecordRow>(
            predicate: #Predicate { $0.metric == name && $0.start >= start && $0.start < end && $0.firstSeen <= time },
            sortBy: [SortDescriptor(\.start)]))
        let marks = try context.fetch(FetchDescriptor<MarkRow>(predicate: #Predicate { $0.metric == name })).compactMap(\.mark)
        let days = LocalDay(start, in: zone)...LocalDay(end.addingTimeInterval(-1), in: zone)
        let state = try state(of: metric)
        guard state.allows(start) else {
            return (rows.compactMap { $0.entry?.record }.filter { state.allows($0.start) },
                    .incomplete(reason: "incomplete_replay (not readable now)"))
        }
        return (rows.compactMap { $0.entry?.record }, SampleLedger.status(asOf: time, days: days, tombstones: marks))
    }

    /// Everything daily values are made from, as of one moment and read once. Nil without a record.
    public func history() throws -> RecordHistory? {
        guard let context = try context(), let info = try info() else { return nil }
        let metrics = Set(Signal.allCases.flatMap(\.inputs)).sorted { $0.rawValue < $1.rawValue }
        var entries: [SampleLedger.Entry] = []
        if ProcessInfo.processInfo.environment["OLD"] != nil {
        for name in metrics.map(\.rawValue) {
            entries += try context.fetch(FetchDescriptor<RecordRow>(predicate: #Predicate { $0.metric == name }))
                .compactMap(\.entry)
        }
        } else {
        // Rows take far more memory than what is kept of them, so only a few thousand are read at a time.
        var sources: [SampleSource: SampleSource] = [:]
        for name in metrics.map(\.rawValue) {
            try self.context()?.enumerate(FetchDescriptor<RecordRow>(predicate: #Predicate { $0.metric == name }),
                                          batchSize: 2000) { row in
                guard var entry = row.entry else { return }
                // Thousands of readings share a source. One copy of its text is enough.
                let source = entry.record.source
                entry.record.source = sources[source] ?? source
                if sources[source] == nil { sources[source] = source }
                entries.append(entry)
            }
        }
        }
        let states = try Dictionary(uniqueKeysWithValues: self.states().map { ($0.metric, $0) })
        return RecordHistory(info: info, entries: entries,
                             tombstones: try context.fetch(FetchDescriptor<MarkRow>()).compactMap(\.mark),
                             states: states, settings: try settingLog())
    }

    // MARK: Files

    /// Nil when there is no record. Each call gets its own context, so a failed one leaves nothing behind.
    private func context(creating: Bool = false) throws -> ModelContext? {
        if open == nil {
            guard creating || FileManager.default.fileExists(atPath: file.path) else { return nil }
            var values = URLResourceValues(), folder = folder
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            let container = try ModelContainer(
                for: Self.schema, configurations: ModelConfiguration(schema: Self.schema, url: file, cloudKitDatabase: .none))
            // Only kept if the files are protected.
            try protect()
            open = container
        }
        let context = ModelContext(open!)
        context.autosaveEnabled = false
        return context
    }

    private func current(_ session: UUID) throws -> ModelContext {
        guard session == token, let context = try context(), try infoRow(context) != nil else { throw RecordError.superseded }
        return context
    }

    private func save(_ context: ModelContext) throws {
        try context.save()
        // The log files next to the store are made again from time to time.
        try protect()
    }

    private func infoRow(_ context: ModelContext?) throws -> InfoRow? { try context?.fetch(FetchDescriptor<InfoRow>()).first }

    private func stateRow(_ metric: MetricType, _ context: ModelContext) throws -> StateRow? {
        let name = metric.rawValue
        return try context.fetch(FetchDescriptor<StateRow>(predicate: #Predicate { $0.metric == name })).first
    }

    /// SwiftData has no setting for this, so it is set on every file and then checked.
    private func protect() throws {
        #if os(iOS)
        let files = FileManager.default
        for path in try files.contentsOfDirectory(atPath: folder.path).map({ folder.appending(path: $0).path }) + [folder.path] {
            func isProtected() throws -> Bool {
                try files.attributesOfItem(atPath: path)[.protectionKey] as? FileProtectionType == .complete
            }
            if try isProtected() { continue }
            try files.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: path)
            #if !targetEnvironment(simulator)
            guard try isProtected() else { throw StoreError.notProtected }
            #endif
        }
        #endif
    }

    /// A deleted row's bytes stay in the store and its log until something overwrites them. This writes
    /// the store afresh and empties the log. It isn't a promise about the storage chip itself.
    private func rewrite() throws {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        var result = sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READWRITE, nil)
        if result == SQLITE_OK { result = sqlite3_busy_timeout(db, 2000) }
        // In memory, so that no temporary copy lands outside the protected folder.
        for command in ["PRAGMA temp_store = MEMORY", "VACUUM"] where result == SQLITE_OK {
            result = sqlite3_exec(db, command, nil, nil, nil)
        }
        // Unlike the PRAGMA, this reports a log that couldn't be emptied because something still reads it.
        if result == SQLITE_OK { result = sqlite3_wal_checkpoint_v2(db, nil, SQLITE_CHECKPOINT_TRUNCATE, nil, nil) }
        guard result == SQLITE_OK else { throw StoreError.notCleaned(result) }
        try protect()
    }
}
