import Foundation
@testable import PulseMoodCore
import Testing

/// From the result on the iPhone to what the Watch shows, without either device. W1 to W9 are the cases of the review.
@MainActor @Suite struct WatchLinkTests {
    /// Several Watches, one of them active, as with WatchConnectivity.
    private final class Air: WatchChannel {
        final class Watch {
            var state: WatchSender.WatchState?
            /// Only the newest waits.
            var message: Data?
        }
        var active: Watch? = Watch()
        var canDeliver = true, canSaveState = true, canLoadState = true
        var sent = 0

        var isReady: Bool { active != nil }
        func loadState() throws -> WatchSender.WatchState? {
            if canLoadState { return active?.state }
            throw CocoaError(.fileReadUnknown)
        }
        func save(_ state: WatchSender.WatchState) throws {
            guard canSaveState else { throw CocoaError(.fileWriteUnknown) }
            active?.state = state
        }
        func deliver(_ message: Data) throws {
            guard canDeliver, let active else { throw CocoaError(.featureUnsupported) }
            (active.message, sent) = (message, sent + 1)
        }
    }
    private let now = at("2026-06-01 09:00"), noon = at("2026-06-02 12:00")
    private let air = Air(), phoneFile = TodayKeeperTests.File(), watchFile = TodayKeeperTests.File(), placeFile = TodayKeeperTests.File()
    private static let made = try! Trends.rebuilt(SyntheticData.history(on: at("2026-06-01 09:00"), zone: utc), now: at("2026-06-01 09:00"), zone: utc)
    private var record: RecordInfo { RecordInfo(startedAt: at("2026-01-01 00:00"), lastSync: now) }

    /// What a restart of the iPhone app keeps.
    private final class Kept { var settings = WatchSender.Settings(), place = TodayKeeper.Place() }
    private let kept = Kept()

    private func phone() -> (WatchSender, TodayKeeper) {
        let kept = kept, now = now
        let s = WatchSender(kept.settings, channel: air) { kept.settings = $0 }
        let t = TodayKeeper(file: phoneFile, last: kept.place) { kept.place = $0 }
        t.onChange = { s.offer($0, now: now) }
        t.open(now: now)
        return (s, t)
    }
    private enum Content { case result, deletion }
    private func content(_ watch: Air.Watch? = nil) throws -> Content? {
        try (watch ?? air.active)?.message.map { try JSONDecoder().decode(WatchMessage.self, from: $0).content == nil ? .deletion : .result }
    }

    // MARK: iPhone

    @Test func nothingIsSentUntilItIsTurnedOn() throws {
        let (s, t) = phone()
        #expect(!s.isNeeded(now: now))
        t.update(Self.made, record: record, now: now, zone: utc)
        try t.discard()
        s.turnOff(t.cleared(now: now), now: now)
        s.reconcile(current: t.snapshot, now: now)
        #expect(air.sent == 0 && !s.isNeeded(now: now) && kept.settings == .init())
        t.update(Self.made, record: record, now: now, zone: utc)
        s.turnOn(sending: t.renewed(now: now), now: now)
        #expect(try content() == .result && air.sent == 1 && s.isNeeded(now: now))
        // Once is enough, also after a restart.
        s.reconcile(current: t.snapshot, now: now)
        let (again, today) = phone()
        again.reconcile(current: today.snapshot, now: now)
        #expect(air.sent == 1)
        // Sample data stays here.
        t.leave()
        t.update(Self.made, record: nil, now: now, zone: utc)
        #expect(air.sent == 1)
    }

    @Test func everyDeletionIsSent() throws {
        let (s, t) = phone()
        s.turnOn(sending: nil, now: now)
        #expect(air.sent == 0)
        t.update(Self.made, record: record, now: now, zone: utc)
        #expect(try content() == .result)
        try t.discard()
        #expect(try content() == .deletion)
        t.update(Self.made, record: record, now: now, zone: utc)
        #expect(try content() == .result)
        s.turnOff(t.cleared(now: now), now: now)
        #expect(try content() == .deletion && !s.isClearing)
        let count = air.sent
        t.update(Self.made, record: record, now: now.addingTimeInterval(60), zone: utc)
        try t.discard()
        #expect(air.sent == count, "Off means off")
        // Turned on again with the same result: newer than the deletion, or the Watch would turn it down.
        t.update(Self.made, record: record, now: now.addingTimeInterval(60), zone: utc)
        let watch = keeper()
        watch.reconcile(.message(try #require(air.active?.message)), now: now)
        s.turnOn(sending: t.renewed(now: now), now: now)
        #expect(try watch.take(#require(air.active?.message), now: now) && watch.snapshot?.state == t.snapshot?.state)
        // After two days, whatever any Watch had is gone by itself.
        s.turnOff(t.cleared(now: now), now: now)
        #expect(s.isNeeded(now: now) && !s.isNeeded(now: now.addingTimeInterval(49 * 3600)))
    }

    /// W4 for each way a result is thrown away, and for turning it off: not sent, then the app was closed.
    @Test(arguments: [true, false]) func aDeletionThatCouldntBeSentIsNotForgotten(staysOn: Bool) throws {
        let (s, t) = phone()
        s.turnOn(sending: nil, now: now)
        t.update(Self.made, record: record, now: now, zone: utc)
        air.canDeliver = false
        if staysOn { try t.discard() } else { s.turnOff(t.cleared(now: now), now: now) }
        #expect(s.isClearing)
        #expect(try content() == .result)

        air.canDeliver = true
        let (restarted, today) = phone()
        restarted.reconcile(current: staysOn ? today.snapshot : nil, now: now)
        #expect(try content() == .deletion && !restarted.isClearing && air.sent == 2)
        restarted.reconcile(now: now)
        #expect(air.sent == 2)
        // A newer result takes the place of a deletion that is still waiting.
        guard staysOn else { return }
        air.canDeliver = false
        today.update(Self.made, record: record, now: now, zone: utc)
        try today.discard()
        today.update(Self.made, record: record, now: now, zone: utc)
        air.canDeliver = true
        restarted.reconcile(now: now)
        #expect(try content() == .result)
    }

    /// W5
    @Test func everyWatchThatHadAResultLosesIt() throws {
        let a = try #require(air.active), b = Air.Watch(), c = Air.Watch()
        let (s, t) = phone()
        s.turnOn(sending: nil, now: now)
        t.update(Self.made, record: record, now: now, zone: utc)
        air.active = b
        s.reconcile(now: now)
        #expect(try content(b) == .result)
        s.turnOff(t.cleared(now: now), now: now)
        #expect(try content(b) == .deletion && content(a) == .result)
        // Also after a restart.
        let (restarted, _) = phone()
        air.active = nil
        restarted.reconcile(now: now)
        #expect(restarted.isClearing)
        air.active = a
        restarted.reconcile(now: now)
        #expect(try content(a) == .deletion && !restarted.isClearing)
        // One that never had anything gets nothing.
        air.active = c
        restarted.reconcile(now: now)
        #expect(c.message == nil)
    }

    @Test func withoutANoteAboutTheWatchNothingIsSent() throws {
        let (s, t) = phone()
        air.canSaveState = false
        s.turnOn(sending: nil, now: now)
        t.update(Self.made, record: record, now: now, zone: utc)
        #expect(air.sent == 0)
        air.canSaveState = true
        s.reconcile(now: now)
        #expect(try content() == .result)
        // A note that can't be read counts as "may hold something".
        air.canLoadState = false
        s.turnOff(t.cleared(now: now), now: now)
        #expect(try content() == .deletion)
    }

    // MARK: Watch

    private func keeper() -> WatchKeeper { WatchKeeper(file: watchFile, place: placeFile) }
    /// Started again, before the last message of the iPhone was looked at.
    private func restarted(at time: Date? = nil) -> WatchKeeper {
        let k = keeper()
        k.open(now: time ?? now)
        return k
    }
    private func ready() -> WatchKeeper {
        let k = restarted()
        k.reconcile(.noMessage, now: now)
        return k
    }
    private func result(_ number: Int, record: Int = 1) throws -> Data {
        try JSONEncoder().encode(WatchMessage(RecoverySnapshot(RecoveryNow(Self.made, now: now, zone: utc), record: record, number: number, healthReadAt: now, now: now)))
    }
    private func deletion(_ number: Int, record: Int = 1) throws -> Data { try JSONEncoder().encode(WatchMessage(clearing: .init(record: record, number: number))) }
    private func later(_ number: Int) -> Data { Data(#"{"record":1,"number":\#(number),"schema":2,"content":"AAAA"}"#.utf8) }
    private func shows(_ k: WatchKeeper, at time: Date? = nil) -> Int? {
        if case .result(let s) = k.page(at: time ?? now, in: utc) { s.number } else { nil }
    }

    @Test func theNewestCountsAlsoAfterARestart() throws {
        let k = ready()
        #expect(try k.take(result(5), now: now) && shows(k) == 5)
        #expect(try !k.take(result(5), now: now) && !k.take(result(4), now: now))
        #expect(try k.take(deletion(7), now: now) && k.page(at: now, in: utc) == .nothing && watchFile.data == nil)

        let again = ready()
        #expect(try !again.take(result(6), now: now) && again.snapshot == nil, "From before the deletion")
        #expect(try again.take(result(8), now: now) && shows(again) == 8)
        // A new record after everything was deleted, then something late from the old one.
        #expect(try again.take(result(9, record: 2), now: now) && !again.take(result(99, record: 1), now: now))
    }

    /// W1 and W2
    @Test(arguments: [true, false]) func aFullDiskBringsNothingOldBack(canDelete: Bool) throws {
        let k = ready()
        k.take(try result(5), now: now)
        (watchFile.canSave, watchFile.canDelete) = (false, canDelete)
        k.take(try deletion(6), now: now)
        let again = restarted()
        #expect((watchFile.data == nil) == canDelete && again.snapshot == nil)
        #expect(try !again.take(result(5), now: now))
        again.reconcile(.noMessage, now: now)
        #expect(again.page(at: now, in: utc) == .nothing)
    }

    /// Nothing at all can be written or deleted. After a restart the old one is still there, so it isn't shown before the last message was looked at.
    @Test func aBrokenDiskShowsNothingBeforeTheLastMessage() throws {
        let k = ready()
        k.take(try result(5), now: now)
        (watchFile.canSave, watchFile.canDelete, placeFile.canSave) = (false, false, false)
        k.take(try deletion(6), now: now)
        for found in [WatchKeeper.Check.noMessage, .failed] {
            let again = restarted()
            #expect(again.page(at: now, in: utc) == .starting)
            again.reconcile(found, now: now)
            #expect(again.page(at: now, in: utc) == .unchecked)
            again.reconcile(.message(try deletion(6)), now: now)
            #expect(again.page(at: now, in: utc) == .nothing)
        }
        // Written as soon as that works, without another message.
        let again = restarted()
        again.reconcile(.message(try deletion(6)), now: now)
        placeFile.canSave = true
        again.open(now: now)
        let last = ready()
        #expect(try last.snapshot == nil && !last.take(result(5), now: now))
    }

    /// Whatever the order of arrival, the newest counts once the place can be read.
    @Test func whileNothingCanBeTakenTheNewestIsHeld() throws {
        func after(_ messages: [Data]) throws -> WatchKeeper {
            (placeFile.data, watchFile.data) = (nil, nil)
            ready().take(try result(5), now: now)
            placeFile.isLocked = true
            let k = restarted()
            k.reconcile(.noMessage, now: now)
            for m in messages { #expect(!k.take(m, now: now)) }
            #expect(k.page(at: now, in: utc) == .unchecked)
            placeFile.isLocked = false
            k.open(now: now)
            return k
        }
        #expect(try after([deletion(9), result(7)]).page(at: now, in: utc) == .nothing)
        #expect(try after([result(7), deletion(9)]).page(at: now, in: utc) == .nothing)
        let update = try after([later(12), result(10)])
        #expect(try update.page(at: now, in: utc) == .needsUpdate && !update.take(result(11), now: now))
        #expect(try shows(after([result(8), result(11), result(9)])) == 11)
        let unreadable = Data("no JSON".utf8)
        #expect(try after([result(8), unreadable]).page(at: now, in: utc) == .needsUpdate)
        #expect(try after([unreadable, result(8)]).page(at: now, in: utc) == .result(#require(after([result(8)]).snapshot)))
        #expect(try after([]).page(at: now, in: utc) == .unchecked)
    }

    /// Without the place it isn't known what is old. Only the last message of the iPhone can say it.
    @Test func aDamagedPlaceTrustsNothingOnTheDisk() throws {
        for damaged in [Data(), Data("no JSON".utf8)] {
            ready().take(try result(5, record: 2), now: now)
            placeFile.data = damaged
            let k = restarted()
            #expect(k.snapshot == nil && watchFile.data == nil)
            #expect(try !k.take(result(3), now: now) && k.page(at: now, in: utc) == .starting)
            k.reconcile(.message(try deletion(6, record: 2)), now: now)
            #expect(try k.page(at: now, in: utc) == .nothing && !k.take(result(5, record: 2), now: now))
            placeFile.data = damaged
            let failed = restarted()
            failed.reconcile(.failed, now: now)
            #expect(failed.page(at: now, in: utc) == .unchecked)
        }
    }

    @Test(arguments: [WatchKeeper.Check.noMessage, .failed]) func aLostOrderIsOnlySetByTheLastMessage(_ found: WatchKeeper.Check) throws {
        ready().take(try deletion(6), now: now)
        placeFile.data = Data("no JSON".utf8)
        let k = restarted()
        #expect(try !k.take(result(5), now: now))
        k.reconcile(found, now: now)
        #expect(k.page(at: now, in: utc) == .unchecked)
        // Also one that arrives after that, and one that can't be read.
        #expect(try !k.take(result(4), now: now) && !k.take(Data("no JSON".utf8), now: now))
        k.reconcile(.message(Data("no JSON".utf8)), now: now)
        k.open(now: now)
        #expect(k.page(at: now, in: utc) == .unchecked && k.snapshot == nil)
        #expect(try !k.take(result(5), now: now))
        k.reconcile(.message(try deletion(6)), now: now)
        #expect(k.page(at: now, in: utc) == .nothing)
        #expect(try !k.take(result(5), now: now) && k.take(result(7), now: now) && shows(k) == 7)
        #expect(try !ready().take(result(6), now: now))
    }

    @Test func afterAFailedConnectionNothingIsClaimed() throws {
        let k = restarted()
        k.stopWaiting(now: now)
        #expect(k.page(at: now, in: utc) == .unchecked)
        #expect(try k.take(result(5), now: now) && shows(k) == 5)
        k.stopWaiting(now: now)
        #expect(shows(k) == 5)
        let again = restarted()
        again.reconcile(.failed, now: now)
        #expect(again.page(at: now, in: utc) == .unchecked)
        again.reconcile(.message(try result(5)), now: now)
        #expect(shows(again) == 5)
        k.take(try deletion(6), now: now)
        #expect(ready().page(at: now, in: utc) == .nothing)
    }

    /// A result that couldn't be saved comes back with the same message, but not after a deletion.
    @Test func aLostResultComesBackWithItsMessage() throws {
        let k = ready()
        watchFile.canSave = false
        k.take(try result(5), now: now)
        #expect(shows(k) == 5)
        watchFile.canSave = true
        let again = restarted()
        again.reconcile(.message(try result(5)), now: now)
        #expect(shows(again) == 5)
        again.take(try deletion(6), now: now)
        #expect(try !again.take(result(6), now: now))
    }

    /// W3
    @Test func whileThePlaceIsOutOfReachNothingIsTaken() throws {
        ready().take(try deletion(6), now: now)
        placeFile.isLocked = true
        let k = restarted()
        k.reconcile(.message(try result(5)), now: now)
        #expect(k.page(at: now, in: utc) == .unchecked)
        #expect(try !k.take(result(7), now: now) && k.snapshot == nil)
        placeFile.isLocked = false
        k.open(now: now)
        #expect(shows(k) == 7)

        placeFile.isLocked = true
        let old = restarted()
        old.take(try result(5), now: now)
        placeFile.isLocked = false
        old.open(now: now)
        old.reconcile(.message(try result(7)), now: now)
        #expect(shows(old) == 7)
    }

    /// The result is protected, so it can arrive while its file is out of reach.
    @Test func arrivesWhileTheWatchIsLocked() throws {
        ready().take(try result(5), now: now)
        watchFile.isLocked = true
        let k = restarted()
        k.reconcile(.message(try result(6)), now: now)
        #expect(shows(k) == 6)
        watchFile.isLocked = false
        // The file still has the older one, which is never opened.
        let again = restarted()
        #expect(again.snapshot == nil)
        again.reconcile(.message(try result(6)), now: now)
        #expect(shows(again) == 6)
    }

    /// Disconnected until noon has passed: the result goes from the disk too, and can't be sent again.
    @Test func goesByItself() throws {
        let k = ready(), data = try result(5)
        k.take(data, now: now)
        k.expire(now: noon.addingTimeInterval(-1))
        #expect(shows(k, at: noon.addingTimeInterval(-1)) == 5)
        // Also before the app had a chance to delete it.
        #expect(k.page(at: noon, in: utc) == .nothing)
        let again = restarted(at: noon)
        #expect(again.snapshot == nil && watchFile.data == nil)
        #expect(!again.take(data, now: noon))
        #expect(!String(decoding: try #require(placeFile.data), as: UTF8.self).contains("direction"))
        // One that arrives too late is never shown.
        #expect(try again.take(result(6), now: noon) && again.snapshot == nil && watchFile.data == nil && !again.take(result(6), now: noon))
    }

    /// W9, and what is said meanwhile.
    @Test func noNewNightIsOnlySaidOnItsDay() throws {
        let k = keeper()
        k.reconcile(.noMessage, now: now)
        #expect(k.page(at: now, in: utc) == .nothing, "Never sent anything")
        let none = RecoverySnapshot(.nothingNew(nil), record: 1, number: 6, healthReadAt: now, now: now)
        k.take(try JSONEncoder().encode(WatchMessage(none)), now: now)
        #expect(k.page(at: now.addingTimeInterval(3600), in: utc) == .noNewNight(none))
        #expect(k.page(at: at("2026-06-02 00:00"), in: utc) == .nothing, "It says nothing about the next night")
        k.expire(now: none.expiresAt.addingTimeInterval(-1))
        #expect(watchFile.data != nil)
        k.expire(now: none.expiresAt)
        #expect(k.snapshot == nil && watchFile.data == nil && !String(decoding: placeFile.data!, as: UTF8.self).contains("healthReadAt"))
    }

    /// W6 and W7
    @Test func oneFromALaterVersionIsNeverGuessedAt() throws {
        let k = ready()
        k.take(try result(5), now: now)
        #expect(k.take(later(9), now: now) && k.page(at: now, in: utc) == .needsUpdate && k.snapshot == nil && watchFile.data == nil)
        #expect(try !k.take(later(9), now: now) && !k.take(result(6), now: now) && k.page(at: now, in: utc) == .needsUpdate)
        let again = ready()
        #expect(try !again.take(result(6), now: now) && again.page(at: now, in: utc) == .needsUpdate)
        // After the update of the app, the same message can be read.
        #expect(try again.take(result(9), now: now) && shows(again) == 9)
        again.take(later(10), now: now)
        #expect(try again.take(deletion(11), now: now) && again.page(at: now, in: utc) == .nothing)
    }

    @Test func somethingUnreadableTakesAwayWhatWasThere() throws {
        let k = ready()
        k.take(try result(5), now: now)
        #expect(k.take(Data("no JSON".utf8), now: now) && !k.take(Data("no JSON".utf8), now: now))
        #expect(k.page(at: now, in: utc) == .needsUpdate && ready().page(at: now, in: utc) == .needsUpdate)
        #expect(try !k.take(result(5), now: now) && k.take(result(6), now: now) && shows(k) == 6)
    }

    /// W8: nothing saved is shown, so nothing can move, before it is known to be the newest that arrived.
    @Test func whatWasSavedWaitsForTheLastMessage() throws {
        ready().take(try result(5), now: now)
        let k = restarted()
        #expect(k.snapshot?.number == 5 && k.page(at: now, in: utc) == .starting)
        k.reconcile(.message(try result(5)), now: now)
        #expect(shows(k) == 5)
    }

    /// The pictures must show what the rule could really say.
    @Test(arguments: OvernightRecovery.State.allCases) func madeUpResultsFitTheRule(_ state: OvernightRecovery.State) throws {
        for isDated in [false, true] {
            let made = RecoverySnapshot.madeUp(state, isDated: isDated, now: now, zone: utc)
            #expect(try RecoverySnapshot.decode(made.encoded()) == made)
            #expect(made.phase(at: now) == (isDated ? .dated : .lastNight) && made.readings.map(\.signal) == OvernightRecovery.signals)
            // For HRV higher is a vote for more, for heart rate lower. Longer sleep doesn't count.
            let d = made.readings.map(\.direction)
            let more = [d[0] == .clearlyHigher, d[1] == .clearlyLower].filter { $0 }.count
            let less = [d[0] == .clearlyLower, d[1] == .clearlyHigher, d[2] == .clearlyLower].filter { $0 }.count
            let expected: OvernightRecovery.State = d[0] == nil || d[1] == nil ? .notEnoughData : more > 0 && less > 0 ? .disagree : more == 2 ? .more : less >= 2 ? .less : more + less == 1 ? .oneSignal : .usual
            #expect(expected == state)
        }
    }
}
