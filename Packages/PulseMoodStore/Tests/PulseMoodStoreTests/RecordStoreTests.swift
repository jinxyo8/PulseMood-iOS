import Foundation
import PulseMoodCore
import PulseMoodStore
import SQLite3
import Testing

/// Every test uses its own folder and made-up data.
@Suite struct RecordStoreTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "record-" + UUID().uuidString)
    static let start = Date(timeIntervalSince1970: 1_780_000_000)
    static let utc = TimeZone(identifier: "UTC")!
    static let watch = SampleSource(bundleId: "com.apple.health.A", deviceModel: "Watch7,5", osVersion: "26.0")

    private func reading(_ value: Double, daysAgo: Double = 1, _ metric: MetricType = .hrvSDNN) -> HealthRecord {
        HealthRecord(QuantitySample(metric: metric, value: value, start: Self.start.addingTimeInterval(-daysAgo * 86_400),
                                    source: Self.watch, timeZoneId: "UTC"))
    }
    private func commit(_ store: RecordStore, add: [HealthRecord] = [], delete: Set<UUID> = [], anchor: String,
                        after days: Double = 0, session: UUID? = nil) async throws {
        var state = RecordState(metric: .hrvSDNN)
        state.anchor = Data(anchor.utf8)
        let now = await store.session()
        try await store.commit(RecordCommit(state: state, inserted: add, deleted: delete),
                               observedAt: Self.start.addingTimeInterval(days * 86_400), zone: Self.utc, session: session ?? now)
    }
    private func all(_ store: RecordStore, asOf days: Double = 1000) async throws -> [HealthRecord] {
        try await store.replay(.hrvSDNN, asOf: Self.start.addingTimeInterval(days * 86_400),
                               from: Self.start.addingTimeInterval(-400 * 86_400), to: Self.start, zone: Self.utc).records
    }
    private func bytes(_ v: Double) -> Data { withUnsafeBytes(of: v.bitPattern.bigEndian) { Data($0) } }
    private func bytes(_ id: UUID) -> Data { withUnsafeBytes(of: id.uuid) { Data($0) } }
    private func filesHold(_ bytes: Data) throws -> Bool {
        try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).contains {
            try Data(contentsOf: $0).range(of: bytes) != nil
        }
    }

    @Test func nothingExistsUntilItBegins() async throws {
        let store = RecordStore(folder: folder)
        #expect(try await store.info() == nil)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        await #expect(throws: RecordError.superseded) { try await commit(store, add: [reading(40)], anchor: "1") }
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        try await store.begin(at: Self.start, zone: Self.utc)
        try await store.begin(at: Self.start.addingTimeInterval(500), zone: Self.utc)
        let info = try #require(try await store.info())
        #expect(info.startedAt == Self.start && info.historyStart == Self.start.addingTimeInterval(-365 * 86_400))
        #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        try await store.deleteAll()
    }

    @Test func survivesReopeningAndKeepsFirstTimes() async throws {
        let a = reading(41.5, daysAgo: 3), b = reading(42, daysAgo: 2)
        var store = RecordStore(folder: folder)
        try await store.begin(at: Self.start, zone: Self.utc)
        try await commit(store, add: [a], anchor: "1")
        store = RecordStore(folder: folder)
        #expect(try await store.state(of: .hrvSDNN).anchor == Data("1".utf8))
        // The same reading again, with a new one.
        try await commit(store, add: [a, b], anchor: "2", after: 1)
        #expect(try await all(store) == [a, b])
        #expect(try await all(store, asOf: 0.5) == [a])
        #expect(try await all(store, asOf: -0.5).isEmpty)
        #expect(try await store.identifiers(.hrvSDNN, from: a.start, to: b.start) == [a.id])
        let hasHRV = try await store.hasRecords(.hrvSDNN), hasSteps = try await store.hasRecords(.stepCount)
        #expect(hasHRV && !hasSteps)
        try await store.deleteAll()
    }

    @Test func deletedReadingLeavesAMarkAndNoBytes() async throws {
        let planted = 87.123456789, kept = 63.987654321
        let gone = reading(planted, daysAgo: 3), stays = reading(kept, daysAgo: 2)
        var store = RecordStore(folder: folder)
        try await store.begin(at: Self.start, zone: Self.utc)
        try await commit(store, add: [gone, stays], anchor: "1")
        #expect(try filesHold(bytes(planted)) && filesHold(bytes(gone.id)), "The search must be able to find it")

        try await commit(store, delete: [gone.id], anchor: "2", after: 1)
        // As after a crash: the report hasn't been cleaned yet, and the list of what to clean is still there.
        store = RecordStore(folder: folder)
        #expect(try await store.pendingRemovals() == [gone.id])
        try await store.cleanFiles()
        #expect(try filesHold(bytes(gone.id)), "Not before the report has been cleaned")
        try await store.finishRemovals([gone.id])
        #expect(try await store.pendingRemovals().isEmpty)
        try await store.cleanFiles()
        #expect(try !filesHold(bytes(planted)))
        #expect(try !filesHold(bytes(gone.id)))
        #expect(try filesHold(bytes(kept)))

        #expect(try await all(store) == [stays])
        let before = try await store.replay(.hrvSDNN, asOf: Self.start, from: gone.start, to: stays.start, zone: Self.utc)
        #expect(before.status != .complete)
        // It still works after the files were written afresh.
        try await commit(store, add: [reading(50)], anchor: "3", after: 2)
        #expect(try await all(store).count == 2)
        try await store.deleteAll()
    }

    @Test func deletingEverythingStopsALateCommit() async throws {
        let store = RecordStore(folder: folder)
        try await store.begin(at: Self.start, zone: Self.utc)
        try await commit(store, add: [reading(40)], anchor: "1")
        let old = await store.session()
        try await store.deleteAll()
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        await #expect(throws: RecordError.superseded) { try await commit(store, add: [reading(41)], anchor: "2", session: old) }
        // Not even into a record started later.
        try await store.begin(at: Self.start, zone: Self.utc)
        await #expect(throws: RecordError.superseded) { try await commit(store, add: [reading(41)], anchor: "2", session: old) }
        #expect(try await all(store).isEmpty)
        #expect(try await RecordStore(folder: folder).state(of: .hrvSDNN).anchor == nil)
        try await store.deleteAll()
    }

    @Test func settingsAreOnlyAdded() async throws {
        let store = RecordStore(folder: folder)
        try await store.note([.mainWatch: "A"], at: Self.start)
        #expect(try await store.settingLog().isEmpty, "Nothing is noted without a record")
        try await store.begin(at: Self.start, zone: Self.utc)
        for (watch, hour) in [("A", 1.0), ("A", 2), ("B", 3)] {
            try await store.note([.mainWatch: watch], at: Self.start.addingTimeInterval(hour * 3600))
        }
        #expect(try await store.settingLog().filter { $0.name == .mainWatch }.map(\.value) == ["A", "B"])
        try await store.deleteAll()
    }

    @Test func keepsTheStartingZoneAndTheWatchChoice() async throws {
        var store = RecordStore(folder: folder)
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        try await store.begin(at: Self.start, zone: tokyo)
        // A second start changes nothing.
        try await store.begin(at: Self.start.addingTimeInterval(60), zone: Self.utc)
        let zone = StartingZone(startedAt: Self.start, log: try await store.settingLog())
        #expect(zone.identifier == "Asia/Tokyo" && zone.isCertain)

        func time(_ hour: Double) -> Date { Self.start.addingTimeInterval(hour * 3600) }
        // The automatic one first, as records from before this version hold it.
        try await store.note([.mainWatch: "a|Watch7,5", .timeZone: "UTC"], at: time(1))
        #expect(WatchChoice(asOf: time(1), in: try await store.settingLog()) == .automatic)
        try await store.note([.mainWatchChoice: WatchChoice.chosen("b|Watch4,1").note], at: time(2))
        // The chosen one has no data, so another is in use. The choice stays.
        try await store.note([.mainWatch: "a|Watch7,5"], at: time(3))
        store = RecordStore(folder: folder)
        #expect(WatchChoice(asOf: time(3), in: try await store.settingLog()) == .chosen("b|Watch4,1"))
        #expect(WatchChoice(asOf: time(1.5), in: try await store.settingLog()) == .automatic)
        #expect(SettingChange.value(of: .mainWatch, asOf: time(3), in: try await store.settingLog()) == "a|Watch7,5")
        try await store.note([.mainWatchChoice: WatchChoice.automatic.note], at: time(4))
        #expect(WatchChoice(asOf: time(4), in: try await store.settingLog()) == .automatic)
        try await store.deleteAll()
    }

    /// A record from before the starting zone, the choice of watch and the first import were noted: only the
    /// notes differ, so they are taken out of the file.
    @Test func anOlderRecordStillGivesValues() async throws {
        var store = RecordStore(folder: folder)
        try await store.begin(at: Self.start, zone: Self.utc)
        let night = HealthRecord(SleepSegment(stage: .core, start: Self.start.addingTimeInterval(-20 * 3600),
                                              end: Self.start.addingTimeInterval(-13 * 3600), source: Self.watch))
        var state = RecordState(metric: .sleepAnalysis)
        state.anchor = Data("1".utf8)
        let session = await store.session(), day = LocalDay(night.end, in: Self.utc)
        try await store.commit(RecordCommit(state: state, inserted: [night]), observedAt: Self.start, zone: Self.utc, session: session)
        let unfinished = try #require(try await store.history())
        #expect(throws: DailyValues.NotReady.firstImportUnfinished) {
            try DailyValues.rebuilt(unfinished, days: day...day, now: Self.start.addingTimeInterval(60))
        }
        try await store.finishSync(at: Self.start.addingTimeInterval(30), session: session)
        try await store.finishSync(at: Self.start.addingTimeInterval(90), session: session)
        #expect(try await store.settingLog().filter { $0.name == .firstImport }.map(\.date) == [Self.start.addingTimeInterval(30)])

        store = RecordStore(folder: FileManager.default.temporaryDirectory.appending(path: "none"))
        var db: OpaquePointer?
        #expect(sqlite3_open(folder.appending(path: "record.store").path, &db) == SQLITE_OK)
        #expect(sqlite3_exec(db, "DELETE FROM ZSETTINGROW", nil, nil, nil) == SQLITE_OK)
        sqlite3_close(db)

        store = RecordStore(folder: folder)
        #expect(try await store.settingLog().isEmpty)
        let old = try #require(try await store.history())
        let then = Self.start.addingTimeInterval(100)
        let v = try DailyValues.asKnown(old, days: day...day, at: then)[.sleepDuration, day]
        #expect(v?.value == 420 && v?.isTimeZoneCertain == false && v?.watch.chosen == nil && v?.watch.inUse == Self.watch.key)
        // The next sync notes the import, but doesn't take away a time that could be looked back at.
        try await store.finishSync(at: Self.start.addingTimeInterval(5 * 86_400), session: await store.session())
        store = RecordStore(folder: folder)
        #expect(try await store.settingLog().map(\.date) == [Self.start.addingTimeInterval(90)])
        let updated = try #require(try await store.history())
        #expect(try DailyValues.asKnown(updated, days: day...day, at: then)[.sleepDuration, day] == v)
        try await store.deleteAll()
        #expect(try await store.history() == nil)
    }

    /// Watch A is chosen and can't be saved, then watch B, and then saving works again.
    @Test func choicesSurviveAFailedSave() async throws {
        var store = RecordStore(folder: folder), unsaved = UnsavedChoices()
        try await store.begin(at: Self.start, zone: Self.utc)
        func time(_ minute: Double) -> Date { Self.start.addingTimeInterval(minute * 60) }
        unsaved.add(.chosen("a"), at: time(10))
        let made = unsaved.changes, saving = store
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await saving.note(made)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try await store.settingLog().filter { $0.name == .mainWatchChoice }.isEmpty)
        unsaved.add(.chosen("b"), at: time(15))
        try await store.note(unsaved.changes)

        // Also no watch for a while, between two.
        for (watch, minute) in [(WatchInUse.watch("a"), 20.0), (.noWatch, 30), (.watch("b"), 40)] {
            try await store.note([.mainWatch: watch.note!], at: time(minute))
        }
        store = RecordStore(folder: folder)
        let log = try await store.settingLog()
        #expect([9, 10, 14, 15].map { WatchChoice(asOf: time($0), in: log) } == [.automatic, .chosen("a"), .chosen("a"), .chosen("b")])
        #expect([19, 25, 35, 45].map { WatchInUse(asOf: time($0), in: log) } == [.unknown, .watch("a"), .noWatch, .watch("b")])
        try await store.deleteAll()
    }

    /// Something else still reads the store, so its log can't be emptied yet.
    @Test func unfinishedCleaningIsNoticedAndRepeated() async throws {
        let planted = 87.123456789, gone = reading(planted, daysAgo: 3)
        let store = RecordStore(folder: folder)
        try await store.begin(at: Self.start, zone: Self.utc)
        try await commit(store, add: [gone, reading(50)], anchor: "1")
        try await commit(store, delete: [gone.id], anchor: "2", after: 1)
        try await store.finishRemovals([gone.id])

        var reader: OpaquePointer?
        #expect(sqlite3_open_v2(folder.appending(path: "record.store").path, &reader, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK)
        #expect(sqlite3_exec(reader, "BEGIN; SELECT count(*) FROM sqlite_master", nil, nil, nil) == SQLITE_OK)
        await #expect(throws: RecordStore.StoreError.self) { try await store.cleanFiles() }
        #expect(sqlite3_exec(reader, "COMMIT", nil, nil, nil) == SQLITE_OK)
        sqlite3_close(reader)

        // Also after a restart.
        let again = RecordStore(folder: folder)
        try await again.cleanFiles()
        #expect(try !filesHold(bytes(planted)) && !filesHold(bytes(gone.id)))
        try await store.deleteAll()
    }

    /// What can't be read any more stays stored, but never gets into a result as if nothing were missing.
    @Test func replayLeavesOutWhatCannotBeRead() async throws {
        let old = reading(40, daysAgo: 200), recent = reading(41, daysAgo: 5)
        let store = RecordStore(folder: folder)
        try await store.begin(at: Self.start, zone: Self.utc)
        try await commit(store, add: [old, recent], anchor: "1")
        let from = Self.start.addingTimeInterval(-365 * 86_400), limit = Self.start.addingTimeInterval(-30 * 86_400)
        func replay(from: Date = from) async throws -> (records: [HealthRecord], status: SampleLedger.ReplayStatus) {
            try await store.replay(.hrvSDNN, asOf: Self.start, from: from, to: Self.start, zone: Self.utc)
        }
        func set(_ change: (inout RecordState) -> Void) async throws {
            var state = try await store.state(of: .hrvSDNN)
            change(&state)
            try await store.commit(RecordCommit(state: state), observedAt: Self.start, zone: Self.utc, session: store.session())
        }
        #expect(try await replay() == ([old, recent], .complete))

        try await set { $0.readableFrom = limit }
        var now = try await replay()
        #expect(now.records == [recent] && now.status != .complete)
        #expect(try await replay(from: limit) == ([recent], .complete))

        try await set { $0.unavailableSince = Self.start }
        now = try await replay(from: limit)
        #expect(now.records.isEmpty && now.status != .complete)
        #expect(try await store.identifiers(.hrvSDNN, from: from, to: Self.start) == [old.id, recent.id])

        try await set { $0.readableFrom = nil; $0.unavailableSince = nil }
        #expect(try await replay() == ([old, recent], .complete))
        try await store.deleteAll()
    }

    // MARK: The saved report

    final class FakeFile: ReportFile, @unchecked Sendable {
        struct Broken: Error {}
        var audit: SavedAudit?
        var fails = false
        private(set) var isDeleting = false
        func markDeleting(_ on: Bool) { isDeleting = on }
        func load() throws -> SavedAudit? { if fails { throw Broken() }; return audit }
        func save(_ audit: SavedAudit) throws { if fails { throw Broken() }; self.audit = audit }
        func deleteAll() throws { if fails { throw Broken() }; audit = nil }
    }

    private func report(_ records: [HealthRecord]) -> SavedAudit {
        SavedAudit(HealthSnapshot(windowStart: Self.start.addingTimeInterval(-90 * 86_400), windowEnd: Self.start,
                                  defaultTimeZoneId: "UTC", quantities: records.compactMap(\.quantity)), readAt: Self.start)
    }

    /// First the last reading of the report is deleted, then one that only the record had.
    @Test func cleaningGoesOnWithoutAReport() async throws {
        let planted = 87.123456789
        let shown = reading(40), older = reading(planted, daysAgo: 200), stays = reading(41, daysAgo: 210)
        let store = RecordStore(folder: folder), file = FakeFile()
        let cleaner = ReportCleaner(file: file, records: store)
        file.audit = report([shown])
        try await store.begin(at: Self.start, zone: Self.utc)
        try await commit(store, add: [shown, older, stays], anchor: "1")
        try await commit(store, delete: [shown.id], anchor: "2", after: 1)
        #expect(try await cleaner.clean(file.audit) == nil)
        #expect(file.audit == nil)

        try await commit(store, delete: [older.id], anchor: "3", after: 2)
        #expect(try await cleaner.clean(file.load()) == nil)
        try await store.cleanFiles()
        #expect(try await store.pendingRemovals().isEmpty)
        #expect(try !filesHold(bytes(planted)) && !filesHold(bytes(older.id)))
        #expect(try await all(store) == [stays])
        try await store.deleteAll()
    }

    /// Writing the report fails after the deletion was stored: nobody gets the old one, also after a restart.
    @Test func anUncleanedReportIsNeverGivenOut() async throws {
        let gone = reading(40), stays = reading(41, daysAgo: 2)
        let store = RecordStore(folder: folder), file = FakeFile()
        file.audit = report([gone, stays])
        try await store.begin(at: Self.start, zone: Self.utc)
        try await commit(store, add: [gone, stays], anchor: "1")
        try await commit(store, delete: [gone.id], anchor: "2", after: 1)
        file.fails = true
        let before = file.audit
        await #expect(throws: FakeFile.Broken.self) { try await ReportCleaner(file: file, records: store).clean(before) }
        #expect(try await store.pendingRemovals() == [gone.id])

        let restarted = ReportCleaner(file: file, records: RecordStore(folder: folder))
        await #expect(throws: FakeFile.Broken.self) { try await restarted.open() }
        file.fails = false
        #expect(try await restarted.open()?.snapshot.quantities.map(\.id) == [stays.id])
        #expect(file.audit?.snapshot.quantities.count == 1)
        #expect(try await store.pendingRemovals().isEmpty)
        try await store.deleteAll()
    }

    /// The record is deleted but the report can't be: nobody gets the report, also after a restart, until it is gone.
    @Test func anUnfinishedDeletionGivesOutNothing() async throws {
        let shown = reading(40)
        let store = RecordStore(folder: folder), file = FakeFile()
        let cleaner = ReportCleaner(file: file, records: store)
        file.audit = report([shown])
        let before = file.audit
        try await store.begin(at: Self.start, zone: Self.utc)
        try await commit(store, add: [shown], anchor: "1")
        try cleaner.startDeleting()
        file.fails = true
        await #expect(throws: FakeFile.Broken.self) { try await cleaner.finishDeleting() }
        #expect(try await store.info() == nil)
        #expect(file.audit != nil && file.isDeleting)

        let restarted = ReportCleaner(file: file, records: RecordStore(folder: folder))
        await #expect(throws: FakeFile.Broken.self) { try await restarted.open() }
        // An update that was still running can't write its copy back either.
        await #expect(throws: ReportCleaner.StillDeleting.self) { try await cleaner.clean(before) }
        file.fails = false
        await #expect(throws: ReportCleaner.StillDeleting.self) { try await cleaner.clean(before) }
        #expect(try await restarted.open() == nil)
        #expect(file.audit == nil && !file.isDeleting)
        #expect(try await cleaner.clean(nil) == nil)
    }

    /// The app is left between cleaning the files and noting the settings.
    @Test func settingsAreNotNotedAfterCancelling() async throws {
        let store = RecordStore(folder: folder)
        try await store.begin(at: Self.start, zone: Self.utc)
        let task = Task {
            try await store.cleanFiles()
            withUnsafeCurrentTask { $0?.cancel() }
            try await store.note([.mainWatch: "A"], at: Self.start)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try await store.settingLog().map(\.name) == [.timeZone])
        try await store.note([.mainWatch: "A"], at: Self.start)
        #expect(try await store.settingLog().count == 2)
        try await store.deleteAll()
    }

    /// Reading goes in parts of 2,000 rows. Nothing may be lost, doubled or changed where they meet.
    @Test func everyReadingComesBackOnce() async throws {
        let store = RecordStore(folder: folder)
        try await store.begin(at: Self.start, zone: Self.utc)
        // The second differs from the first only in its version of watchOS.
        let sources = [Self.watch, SampleSource(bundleId: "com.apple.health.A", deviceModel: "Watch7,5", osVersion: "26.1"),
                       SampleSource(bundleId: "com.apple.health.B", deviceModel: "Watch6,2", osVersion: "26.0")]
        var expected: Set<SampleLedger.Entry> = [], count = 0
        for (metric, amount) in [(MetricType.hrvSDNN, 2000), (.heartRate, 4501)] {
            let readings = (0..<amount).map { i in
                HealthRecord(QuantitySample(metric: metric, value: 40 + Double(i) / 100, start: Self.start.addingTimeInterval(-600 * Double(i + 1)),
                                            source: sources[i % 3], timeZoneId: "UTC"))
            }
            // Two parts, first seen on different days.
            for (part, day) in [(readings[..<1500], 0.0), (readings[1500...], 1.0)] {
                let seen = Self.start.addingTimeInterval(day * 86_400)
                var state = RecordState(metric: metric)
                state.anchor = Data("\(day)".utf8)
                try await store.commit(RecordCommit(state: state, inserted: Array(part), deleted: []), observedAt: seen,
                                       zone: Self.utc, session: store.session())
                expected.formUnion(part.map { SampleLedger.Entry(record: $0, firstObservedAt: seen) })
            }
            count += amount
        }
        let entries = try #require(try await store.history()).entries
        #expect(entries.count == count && Set(entries) == expected)
        try await store.deleteAll()
    }

    /// A made-up year through the real sync. Prints time and size, which real iPhones will differ from.
    @Test func aYearOfReadings() async throws {
        let store = RecordStore(folder: folder)
        let snapshot = SyntheticData.snapshot(days: 365, endingAt: Self.start)
        let source = Fixed(records: Dictionary(grouping: snapshot.records, by: \.metric))
        try await store.begin(at: Self.start, zone: Self.utc)
        let clock = ContinuousClock()
        let importing = try await clock.measure { try await RecordSync(source: source, storage: store).run() }
        let again = try await clock.measure { try await RecordSync(source: source, storage: store).run() }
        var count = 0
        for metric in MetricType.allCases {
            count += try await store.identifiers(metric, from: .distantPast, to: .distantFuture).count
        }
        #expect(count == snapshot.records.count)
        let one = snapshot.quantities[0]
        var state = try await store.state(of: one.metric)
        state.anchor = Data("x".utf8)
        try await store.commit(RecordCommit(state: state, deleted: [one.id]), observedAt: Self.start, zone: Self.utc,
                               session: store.session())
        let cleaning = try await clock.measure {
            try await store.finishRemovals([one.id])
            try await store.cleanFiles()
        }
        // The whole way from the files to a year of values, with the memory it takes at most.
        // The sync above noted the import with today's date.
        let used = Self.peakMemory(), end = Date.now, last = LocalDay(Self.start, in: Self.utc)
        let days = last.advanced(by: -364)...last
        var history: RecordHistory?, values: DailyValues?
        let reading = try await clock.measure { history = try await store.history() }
        let calculating = try clock.measure { values = try DailyValues.rebuilt(#require(history), days: days, now: end) }
        #expect(values?.values.count == 365 * 5 && values?.values.contains { $0.value != nil } == true)
        print("MEASURED values: reading \(reading), calculating \(calculating), peak memory \(used) MB before, \(Self.peakMemory()) MB after")
        let size = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])
            .reduce(0) { $0 + (try $1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }
        print("MEASURED \(count) records, import \(importing), next sync \(again), cleaning \(cleaning), \(size / 1000) kB")
        try await store.deleteAll()
    }

    /// The most this process has ever used, in MB.
    private static func peakMemory() -> Int {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return usage.ru_maxrss / 1_000_000
    }

    struct Fixed: ChangeSource {
        let records: [MetricType: [HealthRecord]]
        func changes(_ metric: MetricType, after anchor: Data?, from start: Date, limit: Int) async throws -> ChangeBatch {
            let from = anchor.flatMap { Int(String(decoding: $0, as: UTF8.self)) } ?? 0
            let part = (records[metric] ?? []).dropFirst(from).prefix(limit)
            return ChangeBatch(inserted: Array(part), deleted: [], anchor: Data(String(from + part.count).utf8))
        }
        func identifiers(_ metric: MetricType, from start: Date, to end: Date) async throws -> Set<UUID> {
            Set((records[metric] ?? []).filter { $0.start >= start && $0.start < end }.map(\.id))
        }
        func hasAny(_ metric: MetricType, from start: Date) async throws -> Bool { records[metric]?.isEmpty == false }
        func readableFrom() async throws -> [MetricType: Date]? { [:] }
    }
}
