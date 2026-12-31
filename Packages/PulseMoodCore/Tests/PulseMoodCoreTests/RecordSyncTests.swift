import Foundation
import Testing
@testable import PulseMoodCore

/// A stand-in for HealthKit with a change log, access limits and faults.
actor FakeHealth: ChangeSource {
    enum Change { case add(HealthRecord), delete(UUID, MetricType) }
    struct Broken: Error {}

    private(set) var log: [Change] = []
    private var present: [UUID: HealthRecord] = [:]
    private var hidden: Set<MetricType> = []
    private var limits: [MetricType: Date]? = [:]
    private var failAfter: Int?
    private var badAnchors = false
    private(set) var listings: [MetricType] = []
    private var hook: (@Sendable () async -> Void)?

    func add(_ records: [HealthRecord]) {
        for r in records { log.append(.add(r)); present[r.id] = r }
    }
    /// `silently` stands for a deletion notice that Health has already thrown away.
    func delete(_ id: UUID, silently: Bool = false) {
        guard let metric = present.removeValue(forKey: id)?.metric else { return }
        log.removeAll { if case .add(let r) = $0 { r.id == id && silently } else { false } }
        if !silently { log.append(.delete(id, metric)) }
    }
    func hide(_ metrics: Set<MetricType>) { hidden = metrics }
    func limit(_ limits: [MetricType: Date]?) { self.limits = limits }
    func fail(afterCalls n: Int?) { failAfter = n }
    func breakAnchors() { badAnchors = true }
    func whenAsked(_ hook: (@Sendable () async -> Void)?) { self.hook = hook }
    func clearListings() { listings = [] }

    private func count() throws {
        guard let n = failAfter else { return }
        if n == 0 { throw Broken() }
        failAfter = n - 1
    }
    private func visible(_ r: HealthRecord) -> Bool {
        !hidden.contains(r.metric) && r.start >= (limits ?? realLimits)[r.metric] ?? .distantPast
    }
    /// What applies although the app can't find it out.
    private var realLimits: [MetricType: Date] = [:]
    func limitSecretly(_ limits: [MetricType: Date]) { self.limits = nil; realLimits = limits }

    func changes(_ metric: MetricType, after anchor: Data?, from start: Date, limit: Int) async throws -> ChangeBatch {
        try count()
        await hook?()
        if badAnchors, anchor != nil { badAnchors = false; throw RecordError.unusableAnchor }
        var i = anchor.flatMap { Int(String(decoding: $0, as: UTF8.self)) } ?? 0
        var inserted: [HealthRecord] = [], deleted: Set<UUID> = []
        while i < log.count, inserted.count + deleted.count < limit {
            switch log[i] {
            case .add(let r): if r.metric == metric, r.start >= start, visible(r), present[r.id] != nil { inserted.append(r) }
            case .delete(let id, let type): if type == metric, !hidden.contains(metric) { deleted.insert(id) }
            }
            i += 1
        }
        return ChangeBatch(inserted: inserted, deleted: deleted, anchor: Data(String(i).utf8))
    }
    func identifiers(_ metric: MetricType, from start: Date, to end: Date) async throws -> Set<UUID> {
        try count()
        listings.append(metric)
        return Set(present.values.filter { $0.metric == metric && visible($0) && $0.start >= start && $0.start < end }.map(\.id))
    }
    func hasAny(_ metric: MetricType, from start: Date) async throws -> Bool {
        try count()
        return present.values.contains { $0.metric == metric && visible($0) && $0.start >= start }
    }
    func readableFrom() async throws -> [MetricType: Date]? { limits }
}

/// Like Health's answers, waiting here doesn't end early when the task is cancelled.
actor Gate {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    func wait() async { if !isOpen { await withCheckedContinuation { waiting.append($0) } } }
    func open() {
        isOpen = true
        waiting.forEach { $0.resume() }
        waiting = []
    }
}

/// Storage with the ledger's rules and nothing on disk.
actor MemoryStorage: RecordStorage {
    private(set) var ledger = SampleLedger()
    private(set) var states: [MetricType: RecordState] = [:]
    private(set) var pending: Set<UUID> = []
    private(set) var commits = 0
    private var current = UUID()
    private var about: RecordInfo?
    private var failAt: Int?

    init(startedAt: Date) {
        about = RecordInfo(startedAt: startedAt)
    }
    func fail(atCommit n: Int?) { failAt = n }
    func deleteAll() {
        ledger = SampleLedger(); states = [:]; pending = []; about = nil; current = UUID()
    }

    func info() -> RecordInfo? { about }
    func session() -> UUID { current }
    func state(of metric: MetricType) -> RecordState { states[metric] ?? RecordState(metric: metric) }
    func hasRecords(_ metric: MetricType) -> Bool { ledger.active.contains { $0.metric == metric } }
    func identifiers(_ metric: MetricType, from start: Date, to end: Date) -> Set<UUID> {
        Set(ledger.active.filter { $0.metric == metric && $0.start >= start && $0.start < end }.map(\.id))
    }
    func commit(_ c: RecordCommit, observedAt: Date, zone: TimeZone, session: UUID) throws {
        guard session == current else { throw RecordError.superseded }
        commits += 1
        if commits == failAt { throw FakeHealth.Broken() }
        ledger.apply(inserted: c.inserted, deleted: c.deleted, observedAt: observedAt, zone: zone)
        states[c.state.metric] = c.state
        pending.formUnion(c.deleted)
    }
    func finishSync(at date: Date, session: UUID) throws {
        guard session == current else { throw RecordError.superseded }
        about?.lastSync = date
    }
}

@Suite struct RecordSyncTests {
    static let start = at("2026-06-01 09:00")
    let health = FakeHealth()
    let storage = MemoryStorage(startedAt: start)

    private func reading(_ value: Double, daysAgo: Double, _ metric: MetricType = .restingHeartRate) -> HealthRecord {
        HealthRecord(q(metric, value, Self.start.addingTimeInterval(-daysAgo * 86_400)))
    }
    private func sync(_ days: Double = 0, batch: Int = 2000) async throws {
        var s = RecordSync(source: health, storage: storage)
        s.batchSize = batch
        s.now = { Self.start.addingTimeInterval(days * 86_400) }
        s.zone = { utc }
        try await s.run()
    }
    private func ids() async -> Set<UUID> { Set(await storage.ledger.active.map(\.id)) }

    @Test func recordsKeepEveryDetail() {
        let s = SyntheticData.snapshot(days: 20, endingAt: Self.start)
        #expect(s.records.compactMap(\.quantity) == s.quantities)
        #expect(s.records.compactMap(\.sleep) == s.sleep)
        #expect(s.records.compactMap(\.workout) == s.workouts)
        let calm = MindfulRecord(start: Self.start, end: Self.start, source: phone, isConfirmedPacedBreathing: true)
        #expect(HealthRecord(calm).mindful == calm)
        #expect(!s.sleep.isEmpty && !s.workouts.isEmpty)
    }

    @Test func importIsFirstSeenAtTheImportNotWhenMeasured() async throws {
        let old = reading(55, daysAgo: 300), tooOld = reading(56, daysAgo: 366)
        await health.add([old, tooOld])
        try await sync()
        #expect(await ids() == [old.id])
        #expect(await storage.ledger.entries[old.id]?.firstObservedAt == Self.start)
        let before = Self.start.addingTimeInterval(-86_400), day = LocalDay(old.start, in: utc)
        #expect(await storage.ledger.replay(asOf: before, days: day...day, zone: utc).records.isEmpty)
        try await sync(1)
        #expect(await storage.ledger.entries[old.id]?.firstObservedAt == Self.start)
        #expect(await storage.info()?.lastSync == Self.start.addingTimeInterval(86_400))
    }

    @Test func emptyBatchRemovesNothing() async throws {
        let a = reading(55, daysAgo: 2)
        await health.add([a])
        try await sync()
        for day in 1...3 { try await sync(Double(day)) }
        #expect(await ids() == [a.id])
        #expect(await storage.pending.isEmpty)
    }

    /// Stops after every possible commit and every possible question to Health, then carries on.
    @Test func stoppingAnywhereGivesTheSameRecord() async throws {
        let records = (0..<25).map { reading(50 + Double($0), daysAgo: Double($0)) }
            + (0..<5).map { reading(40, daysAgo: Double($0), .hrvSDNN) }
        await health.add(records)
        try await sync(batch: 4)
        let expected = await ids(), total = await storage.commits
        #expect(expected.count == 30 && total > 7)

        for stop in 1...total {
            let other = MemoryStorage(startedAt: Self.start)
            await other.fail(atCommit: stop)
            var s = RecordSync(source: health, storage: other)
            s.batchSize = 4
            s.now = { Self.start }
            await #expect(throws: FakeHealth.Broken.self) { try await s.run() }
            await other.fail(atCommit: nil)
            try await s.run()
            #expect(Set(await other.ledger.active.map(\.id)) == expected)
            #expect(await other.ledger.tombstones.isEmpty)
        }
        for stop in 0..<20 {
            let other = MemoryStorage(startedAt: Self.start)
            await health.fail(afterCalls: stop)
            var s = RecordSync(source: health, storage: other)
            s.batchSize = 4
            s.now = { Self.start }
            await #expect(throws: FakeHealth.Broken.self) { try await s.run() }
            await health.fail(afterCalls: nil)
            try await s.run()
            #expect(Set(await other.ledger.active.map(\.id)) == expected)
        }
    }

    @Test func deletingReplacingAndReappearing() async throws {
        let old = reading(58, daysAgo: 1), new = reading(55, daysAgo: 1)
        await health.add([old])
        try await sync()
        await health.delete(old.id)
        await health.add([new])
        try await sync(1)
        #expect(await ids() == [new.id])
        #expect(await storage.pending == [old.id])
        let mark = try #require(await storage.ledger.tombstones.first)
        #expect(mark.firstObservedAt == Self.start && mark.deletedAt == Self.start.addingTimeInterval(86_400))
        let text = String(decoding: try JSONEncoder().encode(mark), as: UTF8.self)
        #expect(!text.contains("58") && !text.contains(old.id.uuidString))

        // It comes back later: known only from then on.
        await health.add([old])
        try await sync(2)
        #expect(await storage.ledger.entries[old.id]?.firstObservedAt == Self.start.addingTimeInterval(2 * 86_400))
        // Added and deleted between two syncs: never stored.
        let brief = reading(60, daysAgo: 1)
        await health.add([brief])
        await health.delete(brief.id)
        try await sync(3)
        #expect(await !ids().contains(brief.id))
        #expect(await storage.ledger.tombstones.count == 1)
    }

    /// Deleting the last reading is a deletion. Losing access to all of them is not.
    @Test func lastReadingDeletedVersusTypeGone() async throws {
        let only = reading(55, daysAgo: 3), beat = reading(70, daysAgo: 3, .heartRate)
        await health.add([only, beat])
        try await sync()
        await health.delete(only.id)
        try await sync(1)
        #expect(await ids() == [beat.id])
        #expect(await storage.state(of: .restingHeartRate).unavailableSince == nil)

        await health.hide([.heartRate])
        for day in [2.0, 9, 20] { try await sync(day) }
        #expect(await ids() == [beat.id])
        let state = await storage.state(of: .heartRate)
        #expect(state.unavailableSince == Self.start.addingTimeInterval(2 * 86_400))
        #expect(!state.allows(beat.start))

        // Back again, together with something recorded in between.
        let later = reading(72, daysAgo: -5, .heartRate)
        await health.add([later])
        await health.hide([])
        try await sync(21)
        #expect(await ids() == [beat.id, later.id])
        #expect(await storage.state(of: .heartRate).allows(beat.start))
        #expect(await storage.ledger.entries[beat.id]?.firstObservedAt == Self.start)
    }

    @Test func limitedHistoryIsKeptButNotUsed() async throws {
        let old = reading(55, daysAgo: 200), recent = reading(56, daysAgo: 5)
        await health.add([old, recent])
        try await sync()
        let limit = Self.start.addingTimeInterval(-30 * 86_400)
        await health.limit([.restingHeartRate: limit])
        try await sync(8)
        #expect(await ids() == [old.id, recent.id])
        let state = await storage.state(of: .restingHeartRate)
        #expect(!state.allows(old.start) && state.allows(recent.start) && state.allows(limit))
        #expect(!state.allows(limit.addingTimeInterval(-1)))
        // Inside the shared part, a missing reading is still found.
        await health.delete(recent.id, silently: true)
        await health.add([reading(57, daysAgo: 4)])
        try await sync(16)
        #expect(await ids().contains(old.id))
        #expect(await !ids().contains(recent.id))
        // Everything shared again: history the app never saw is read now.
        let hidden = reading(54, daysAgo: 150)
        await health.limit([:])
        await health.add([hidden])
        try await sync(17)
        #expect(await ids().isSuperset(of: [old.id, hidden.id]))
        #expect(await storage.state(of: .restingHeartRate).allows(old.start))
    }

    /// Built without the iOS 27 call, the app can't know the limit and must not guess.
    @Test func unknownLimitIsNeverADeletion() async throws {
        let records = [200.0, 100, 40, 32, 3].map { reading(50, daysAgo: $0) }
        await health.add(records)
        try await sync()
        await health.limitSecretly([.restingHeartRate: Self.start.addingTimeInterval(-35 * 86_400)])
        try await sync(8)
        #expect(await ids() == Set(records.map(\.id)))
    }

    @Test func fullCheckFindsDeletionsWithoutANotice() async throws {
        let a = reading(55, daysAgo: 100), b = reading(56, daysAgo: 2)
        await health.add([a, b])
        try await sync()
        await health.delete(a.id, silently: true)
        try await sync(6.9)
        #expect(await ids() == [a.id, b.id])
        #expect(await health.listings.isEmpty)
        try await sync(7)
        #expect(await ids() == [b.id])
        #expect(await storage.pending == [a.id])
        await health.clearListings()
        try await sync(7.1)
        #expect(await health.listings.isEmpty, "Once a week per type")
    }

    @Test func interruptedFullCheckRemovesNothing() async throws {
        let a = reading(55, daysAgo: 100), b = reading(56, daysAgo: 2)
        await health.add([a, b])
        try await sync()
        await health.delete(a.id, silently: true)
        // HRV and heart rate come first with two questions each; this fails halfway through the list.
        await health.fail(afterCalls: 4 + 2 + 11)
        await #expect(throws: FakeHealth.Broken.self) { try await sync(8) }
        #expect(await ids() == [a.id, b.id])
        #expect(await health.listings.count > 5)
        await health.fail(afterCalls: nil)
        try await sync(8)
        #expect(await ids() == [b.id])
    }

    @Test func unusableAnchorReadsAgainWithoutDuplicates() async throws {
        let a = reading(55, daysAgo: 10), b = reading(56, daysAgo: 2)
        await health.add([a, b])
        try await sync()
        await health.breakAnchors()
        await health.delete(a.id, silently: true)
        // The first type asked gets the bad answer, so use one that has data.
        let first = MetricType.allCases[0]
        let c = HealthRecord(q(first, 40, Self.start.addingTimeInterval(-86_400)))
        await health.add([c])
        try await sync(1)
        #expect(await storage.ledger.entries[b.id]?.firstObservedAt == Self.start)
        #expect(await storage.ledger.entries[c.id] != nil)
        #expect(await storage.state(of: first).lastFullCheck == Self.start.addingTimeInterval(86_400))
    }

    @Test func deletingTheRecordStopsARunningSync() async throws {
        await health.add([reading(55, daysAgo: 1)])
        let storage = storage
        await health.whenAsked { await storage.deleteAll() }
        await #expect(throws: RecordError.superseded) { try await sync() }
        #expect(await storage.ledger.entries.isEmpty)
        await health.whenAsked(nil)
        try await sync(1)
        #expect(await storage.ledger.entries.isEmpty, "Nothing is recorded until the user agrees again")
    }

    /// The app went to the background while Health was still answering: the answer isn't stored.
    @Test func anAnswerAfterCancellingIsNotStored() async throws {
        let a = reading(55, daysAgo: 1)
        await health.add([a])
        let (health, storage) = (health, storage)
        await health.whenAsked { withUnsafeCurrentTask { $0?.cancel() } }
        let task = Task {
            var s = RecordSync(source: health, storage: storage)
            s.now = { Self.start }
            try await s.run()
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(await storage.commits == 0)
        #expect(await storage.states.isEmpty)
        #expect(await storage.info()?.lastSync == nil)
        await health.whenAsked(nil)
        try await sync()
        #expect(await ids() == [a.id])
    }

    /// Active, inactive and active again, or locked and unlocked, while Health is still answering. The late
    /// answer isn't stored, and coming back waits for the stopped update and then does it afresh.
    @Test(arguments: [true, false]) @MainActor func leavingDuringAReadStoresNothing(byLocking: Bool) async throws {
        let a = reading(55, daysAgo: 1)
        await health.add([a])
        let (health, storage) = (health, storage)
        let updates = ForegroundTask()
        let (asked, ask) = AsyncStream.makeStream(of: Void.self)
        let answer = Gate()
        await health.whenAsked {
            ask.yield()
            await answer.wait()
        }
        var runs = 0
        let update: @MainActor () async -> Void = {
            runs += 1
            var s = RecordSync(source: health, storage: storage)
            s.now = { Self.start }
            try? await s.run()
        }
        await updates.run(update)
        #expect(runs == 0, "Not before the app is active")

        updates.update(isActive: true)
        let first = Task { await updates.run(update) }
        for await _ in asked { break }
        if byLocking { updates.update(isUnlocked: false) } else { updates.update(isActive: false) }
        #expect(!updates.mayRun && updates.isRunning)
        await updates.run(update)
        #expect(runs == 1)
        updates.update(isActive: true, isUnlocked: true)
        await health.whenAsked(nil)
        let second = Task { await updates.run(update) }
        try await Task.sleep(for: .milliseconds(50))
        #expect(runs == 1, "One at a time")
        #expect(await storage.commits == 0)
        await answer.open()
        await first.value
        await second.value
        #expect(runs == 2 && !updates.isRunning)
        #expect(await ids() == [a.id])
        #expect(await storage.info()?.lastSync == Self.start)
    }

    /// Whoever shows results made from a reading hears of its deletion before it is stored.
    @Test func deletionsAreAnnouncedFirst() async throws {
        let a = reading(55, daysAgo: 1)
        await health.add([a])
        try await sync()
        await health.delete(a.id)
        let storage = storage
        try await confirmation { announced in
            try await RecordSync(source: health, storage: storage).run(willDelete: { ids in
                #expect(ids == [a.id])
                #expect(await storage.ledger.entries[a.id] != nil)
                announced()
            })
        }
        #expect(await storage.ledger.entries.isEmpty)
    }

    /// Losing a type, losing only its older history, and getting either back all change what results are made from.
    @Test func changedAccessIsAnnouncedFirst() async throws {
        await health.add([reading(55, daysAgo: 200), reading(56, daysAgo: 5), reading(70, daysAgo: 5, .heartRate)])
        try await sync()
        let limit = Self.start.addingTimeInterval(-30 * 86_400), storage = storage
        func run() async throws -> [MetricType] {
            let heard = Heard()
            try await RecordSync(source: health, storage: storage).run(willChangeAccess: { metric in
                await heard.add(metric, await storage.state(of: metric))
            })
            for (metric, before) in await heard.all {
                let after = await storage.state(of: metric)
                #expect((before.readableFrom, before.unavailableSince) != (after.readableFrom, after.unavailableSince), "Not stored before it was announced")
            }
            return await heard.all.map(\.0)
        }
        #expect(try await run().isEmpty)
        await health.limit([.restingHeartRate: limit])
        #expect(try await run() == [.restingHeartRate])
        await health.hide([.heartRate])
        #expect(try await run() == [.heartRate])
        #expect(try await run().isEmpty, "Once is enough")
        await health.limit([:])
        await health.hide([])
        #expect(Set(try await run()) == [.restingHeartRate, .heartRate])
    }
    private actor Heard {
        var all: [(MetricType, RecordState)] = []
        func add(_ metric: MetricType, _ state: RecordState) { all.append((metric, state)) }
    }

    /// The saved result of Today couldn't be removed, or the app was stopped there. The record stays as it was, and the next run asks again.
    @Test(arguments: [true, false]) func nothingIsStoredWhileAnOldResultIsLeft(byDeletion: Bool) async throws {
        let a = reading(55, daysAgo: 1), b = reading(56, daysAgo: 40)
        await health.add([a, b])
        try await sync()
        if byDeletion { await health.delete(a.id) } else { await health.limit([.restingHeartRate: Self.start.addingTimeInterval(-30 * 86_400)]) }
        let before = await storage.state(of: .restingHeartRate), synced = await storage.info()?.lastSync
        for _ in 0..<2 {
            await #expect(throws: CocoaError.self) {
                try await RecordSync(source: health, storage: storage).run(willDelete: { _ in throw CocoaError(.fileWriteUnknown) },
                                                                           willChangeAccess: { _ in throw CocoaError(.fileWriteUnknown) })
            }
            #expect(await ids() == [a.id, b.id])
            #expect(await storage.state(of: .restingHeartRate) == before)
            #expect(await storage.info()?.lastSync == synced)
        }
        try await sync()
        #expect(await storage.state(of: .restingHeartRate) != before)
        #expect(await ids() == (byDeletion ? [b.id] : [a.id, b.id]))
    }

    @Test func aGapCountsOnlyIfTheReadingWasKnown() {
        let day = LocalDay(Self.start, in: utc), seen = Self.start, deleted = seen.addingTimeInterval(86_400)
        let mark = SampleLedger.Tombstone(metric: .hrvSDNN, day: day, firstObservedAt: seen, deletedAt: deleted)
        func status(_ t: Date) -> SampleLedger.ReplayStatus { SampleLedger.status(asOf: t, days: day...day, tombstones: [mark]) }
        #expect(status(seen.addingTimeInterval(-1)) == .complete)
        #expect(status(seen) != .complete)
        #expect(status(deleted.addingTimeInterval(-1)) != .complete)
        #expect(status(deleted) == .complete)
    }

    @Test func settingsAreNotedOnlyWhenTheyChange() {
        func settings(_ watch: String, at date: Date) -> [SettingChange] {
            [.init(name: .mainWatch, value: watch, date: date), .init(name: .timeZone, value: "UTC", date: date)]
        }
        var log: [SettingChange] = []
        log += SettingChange.missing(from: log, of: settings("A", at: Self.start))
        #expect(log.count == 2)
        let later = Self.start.addingTimeInterval(60)
        #expect(SettingChange.missing(from: log, of: settings("A", at: later)).isEmpty)
        log += SettingChange.missing(from: log, of: settings("B", at: later))
        #expect(log.count == 3)
        #expect(SettingChange.value(of: .mainWatch, asOf: later.addingTimeInterval(-1), in: log) == "A")
        #expect(SettingChange.value(of: .mainWatch, asOf: later, in: log) == "B")
        #expect(SettingChange.value(of: .mainWatch, asOf: Self.start.addingTimeInterval(-1), in: log) == nil)
    }

    @Test func deletedReadingsLeaveTheSavedReport() throws {
        let full = SyntheticData.snapshot(days: 90, endingAt: Self.start)
        var saved = SavedAudit(full, readAt: Self.start)
        let unknown = saved.remove([UUID()]), workouts = saved.remove(Set(full.workouts.map(\.id)))
        #expect(!unknown && workouts)
        #expect(saved.snapshot.workouts.isEmpty && saved.snapshot.quantities == full.quantities)
        // Deleted on purpose, so it isn't a type that went missing.
        #expect(saved.noLongerReadable.isEmpty)
        let newest = try #require(full.quantities.filter { $0.metric == .heartRate }.max { $0.start < $1.start })
        saved.remove([newest.id])
        let reopened = try SavedAudit.decode(saved.encoded(), fileDate: .distantPast)
        #expect(!reopened.snapshot.quantities.contains { $0.id == newest.id })
    }
}
