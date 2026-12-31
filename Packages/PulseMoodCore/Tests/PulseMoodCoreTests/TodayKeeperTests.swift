import Foundation
@testable import PulseMoodCore
import Testing

@MainActor @Suite struct TodayKeeperTests {
    /// A file in memory that can be locked.
    final class File: TodayFile, @unchecked Sendable {
        var data: Data?
        var isLocked = false
        var canDelete = true, canSave = true
        func check() throws { if isLocked { throw CocoaError(.fileReadNoPermission) } }
        func load() throws -> Data? { try check(); return data }
        func save(_ new: Data) throws { try check(); if canSave { data = new } else { throw CocoaError(.fileWriteUnknown) } }
        func delete() throws { try check(); if canDelete { data = nil } else { throw CocoaError(.fileWriteUnknown) } }
    }

    private let now = at("2026-06-01 09:00")
    private let file = File()
    private func keeper(_ last: Int = 0) -> TodayKeeper {
        var place = TodayKeeper.Place()
        place.number = last
        return TodayKeeper(file: file, last: place) { _ in }
    }
    /// Calculated once for all tests.
    private static let made = try! Trends.rebuilt(SyntheticData.history(on: at("2026-06-01 09:00"), zone: utc), now: at("2026-06-01 09:00"), zone: utc)
    private var record: RecordInfo { RecordInfo(startedAt: at("2026-01-01 00:00"), lastSync: now) }

    @Test func opensWithWhatWasSaved() throws {
        let made = Self.made, first = keeper()
        first.update(made, record: record, now: now, zone: utc)
        let saved = try #require(first.snapshot)
        #expect(saved.kind == .result && !first.isFromEarlier && file.data != nil)

        let second = keeper(saved.number)
        second.open(now: now.addingTimeInterval(3600))
        #expect(second.snapshot == saved && second.isFromEarlier)
        // The same again keeps its number, so that nothing is sent twice.
        second.update(made, record: record, now: now.addingTimeInterval(3600), zone: utc)
        #expect(second.snapshot == saved && !second.isFromEarlier)
        // A newer look at Health is news, even with the same result.
        var later = record
        later.lastSync = now.addingTimeInterval(7200)
        second.update(made, record: later, now: now.addingTimeInterval(7200), zone: utc)
        #expect(second.snapshot?.number ?? 0 > saved.number && second.snapshot?.replaces(saved) == true)
    }

    @Test func oldOrOtherRulesAreNeverOpened() throws {
        let first = keeper()
        first.update(Self.made, record: record, now: now, zone: utc)
        let good = try #require(file.data)
        for time in [at("2026-06-02 12:00"), at("2026-06-10 09:00")] {
            file.data = good
            let k = keeper()
            k.open(now: time)
            #expect(k.snapshot == nil && file.data == nil)
        }
        for bad in [String(decoding: good, as: UTF8.self).replacingOccurrences(of: RecoveryParameters().version, with: "9"), "no JSON", #"{"schema":9}"#] {
            file.data = Data(bad.utf8)
            let k = keeper()
            k.open(now: now)
            #expect(k.snapshot == nil && file.data == nil, "\(bad)")
        }
        // Locked is no reason to delete it.
        (file.data, file.isLocked) = (good, true)
        let k = keeper()
        k.open(now: now)
        file.isLocked = false
        #expect(k.snapshot == nil && file.data == good)
        k.open(now: now)
        #expect(k.snapshot != nil)
    }

    @Test func goesWithWhatItWasMadeFrom() throws {
        let k = keeper()
        k.update(Self.made, record: record, now: now, zone: utc)
        try k.discard()
        #expect(k.snapshot == nil && file.data == nil)

        k.update(Self.made, record: record, now: now, zone: utc)
        k.expire(now: at("2026-06-02 11:59"))
        #expect(k.snapshot != nil)
        k.expire(now: at("2026-06-02 12:00"))
        #expect(k.snapshot == nil && file.data == nil)
    }

    /// A deletion in Health is only stored once this has worked, so a restart can't bring the result back.
    @Test func aFailedDeletionCantBringItBack() throws {
        let k = keeper()
        k.update(Self.made, record: record, now: now, zone: utc)
        // The file can't be removed: it is emptied.
        file.canDelete = false
        try k.discard()
        let restarted = keeper()
        restarted.open(now: now)
        #expect(k.snapshot == nil && restarted.snapshot == nil)
        // Nothing works: the change must wait, and says so.
        (file.canDelete, file.canSave) = (true, true)
        k.update(Self.made, record: record, now: now, zone: utc)
        (file.canDelete, file.canSave) = (false, false)
        #expect(throws: CocoaError.self) { try k.discard() }
        #expect(k.snapshot == nil)
    }

    /// The saved one goes even while made-up data is on the screen, which stays.
    @Test func sampleDataOnTheScreenDoesntProtectIt() throws {
        let k = keeper()
        k.update(Self.made, record: record, now: now, zone: utc)
        k.leave()
        k.update(Self.made, record: nil, now: now, zone: utc)
        try k.discard(keepingScreen: true)
        #expect(k.snapshot != nil && file.data == nil)
    }

    /// Reading Health again and again doesn't keep a night any longer.
    @Test func repeatedReadsExtendNothing() throws {
        let k = keeper()
        k.update(Self.made, record: record, now: now, zone: utc)
        let first = try #require(k.snapshot)
        for hours in [3.0, 10, 20] {
            var later = record
            later.lastSync = now.addingTimeInterval(hours * 3600)
            for zone in ["Asia/Tokyo", "America/Los_Angeles", "UTC"] {
                k.update(Self.made, record: later, now: now.addingTimeInterval(hours * 3600), zone: TimeZone(identifier: zone)!)
                guard let s = k.snapshot, s.kind == .result else { continue }
                #expect(s.night == first.night && s.validUntil == first.validUntil && s.expiresAt == first.expiresAt && s.datedFrom == first.datedFrom)
            }
        }
        // After its deadline, in every place.
        for zone in ["Asia/Tokyo", "America/Los_Angeles", "UTC"] {
            k.update(Self.made, record: record, now: at("2026-06-02 12:00"), zone: TimeZone(identifier: zone)!)
            #expect(k.snapshot?.kind == .unavailable && file.data == nil, "\(zone)")
        }
    }

    @Test func sampleDataIsNeverSaved() throws {
        let k = keeper()
        k.update(Self.made, record: nil, now: now, zone: utc)
        #expect(k.snapshot != nil && file.data == nil)
        k.leave()
        #expect(k.snapshot == nil)
    }

    /// Without a newer night the old file goes, so that the next start can't show it as the latest.
    @Test func nothingNewReplacesTheSavedOne() throws {
        let k = keeper()
        k.update(Self.made, record: record, now: now, zone: utc)
        let old = try #require(k.snapshot)
        let bare = Trends(.madeUp(Array(repeating: MadeUpNight(nil), count: 40), days: 30...39), [], today: LocalDay(number: 39))
        k.update(bare, record: record, now: Date(timeIntervalSince1970: 39.4 * 86_400), zone: utc)
        #expect(k.snapshot?.kind == .unavailable && file.data == nil && k.snapshot?.replaces(old) == true)
    }
}
