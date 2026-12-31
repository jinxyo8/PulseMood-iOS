import Foundation
@testable import PulseMoodCore
import Testing

/// From the result on the iPhone to what the Watch keeps, without either device.
@MainActor @Suite struct WatchLinkTests {
    private final class Air {
        var isOff = false
        /// Only the newest waits, as with WatchConnectivity.
        var context: Data?
        var sent = 0
        func deliver(_ data: Data) throws {
            if isOff { throw CocoaError(.featureUnsupported) }
            (context, sent) = (data, sent + 1)
        }
    }
    private let now = at("2026-06-01 09:00"), noon = at("2026-06-02 12:00")
    private let air = Air(), phoneFile = TodayKeeperTests.File(), watchFile = TodayKeeperTests.File()
    private static let made = try! Trends.rebuilt(SyntheticData.history(on: at("2026-06-01 09:00"), zone: utc), now: at("2026-06-01 09:00"), zone: utc)
    private var record: RecordInfo { RecordInfo(startedAt: at("2026-01-01 00:00"), lastSync: now) }

    private func sender(_ settings: WatchSender.Settings = .init(), keep: @escaping (WatchSender.Settings) -> Void = { _ in }) -> WatchSender {
        WatchSender(settings, keep: keep) { [air] in try air.deliver($0) }
    }
    private func today(_ sender: WatchSender) -> TodayKeeper {
        let k = TodayKeeper(file: phoneFile, last: .init()) { _ in }
        k.onChange = { sender.offer($0) }
        return k
    }
    private func sentKind() throws -> RecoverySnapshot.Kind? { try air.context.map { try RecoverySnapshot.decode($0).kind } }

    // MARK: iPhone

    @Test func nothingIsSentUntilItIsTurnedOn() throws {
        let s = sender(), t = today(s)
        t.update(Self.made, record: record, now: now, zone: utc)
        try t.discard()
        s.turnOff(t.cleared(now: now))
        s.send { t.cleared(now: now) }
        #expect(air.sent == 0)
        t.update(Self.made, record: record, now: now, zone: utc)
        s.turnOn(sending: t.snapshot)
        #expect(try sentKind() == .result && air.sent == 1)
        // Sample data stays here.
        t.leave()
        t.update(Self.made, record: nil, now: now, zone: utc)
        #expect(air.sent == 1)
    }

    @Test func everyDeletionIsSent() throws {
        let s = sender(), t = today(s)
        s.turnOn(sending: nil)
        #expect(air.sent == 0)
        t.update(Self.made, record: record, now: now, zone: utc)
        #expect(try sentKind() == .result)
        try t.discard()
        #expect(try sentKind() == .cleared)
        t.update(Self.made, record: record, now: now, zone: utc)
        #expect(try sentKind() == .result)
        s.turnOff(t.cleared(now: now))
        #expect(try sentKind() == .cleared && !s.settings.mustClear)
        let count = air.sent
        t.update(Self.made, record: record, now: now.addingTimeInterval(60), zone: utc)
        try t.discard()
        #expect(air.sent == count, "Off means off")
    }

    /// Turned off before the system's service was ready, and then the app was closed.
    @Test func aDeletionThatCouldntBeSentIsNotForgotten() throws {
        var kept = WatchSender.Settings()
        let s = sender(keep: { kept = $0 }), t = today(s)
        s.turnOn(sending: nil)
        t.update(Self.made, record: record, now: now, zone: utc)
        air.isOff = true
        s.turnOff(t.cleared(now: now))
        #expect(kept.mustClear && !kept.isOn)
        #expect(try sentKind() == .result)
        air.isOff = false
        let restarted = sender(kept, keep: { kept = $0 })
        restarted.send { t.cleared(now: now) }
        #expect(try sentKind() == .cleared && !kept.mustClear)
        restarted.send { t.cleared(now: now) }
        #expect(try RecoverySnapshot.decode(try #require(air.context)).kind == .cleared && air.sent == 2)
    }

    // MARK: Watch

    private func result(_ number: Int, record: Int = 1) throws -> Data {
        try RecoverySnapshot(RecoveryNow(Self.made, now: now, zone: utc), record: record, number: number, healthReadAt: now, now: now).encoded()
    }

    @Test func theNewestCountsAlsoAfterARestart() throws {
        let k = WatchKeeper(file: watchFile)
        #expect(try k.take(result(5), now: now) && k.snapshot?.kind == .result)
        #expect(try !k.take(result(5), now: now) && !k.take(result(4), now: now))
        #expect(try k.take(RecoverySnapshot.cleared(record: 1, number: 7, now: now).encoded(), now: now))
        #expect(k.snapshot?.state == nil)

        let restarted = WatchKeeper(file: watchFile)
        restarted.open(now: now)
        #expect(try !restarted.take(result(6), now: now) && restarted.snapshot?.kind == .cleared, "From before the deletion")
        #expect(try restarted.take(result(8), now: now) && restarted.snapshot?.kind == .result)
        // A new record after everything was deleted, then something late from the old one.
        #expect(try restarted.take(result(9, record: 2), now: now) && !restarted.take(result(99, record: 1), now: now))
    }

    /// Disconnected until noon has passed: the result goes from the disk too, and can't be sent again.
    @Test func goesByItself() throws {
        let k = WatchKeeper(file: watchFile), data = try result(5)
        k.take(data, now: now)
        k.expire(now: noon.addingTimeInterval(-1))
        #expect(k.snapshot?.kind == .result)
        let restarted = WatchKeeper(file: watchFile)
        restarted.open(now: noon)
        #expect(restarted.snapshot?.kind == .cleared && restarted.snapshot?.number == 5)
        #expect(!restarted.take(data, now: noon))
        #expect(!String(decoding: try #require(watchFile.data), as: UTF8.self).contains("direction"))
        // One that arrives too late is never shown.
        #expect(try restarted.take(result(6), now: noon) && restarted.snapshot?.kind == .cleared && restarted.snapshot?.number == 6)
    }

    @Test func oneFromALaterVersionIsNeverGuessedAt() throws {
        let k = WatchKeeper(file: watchFile), newer = Data(#"{"schema":2}"#.utf8)
        k.take(try result(5), now: now)
        #expect(k.take(newer, now: now) && k.needsUpdate && k.snapshot?.kind == .cleared)
        #expect(!k.take(newer, now: now) && !k.take(Data("no JSON".utf8), now: now) && k.needsUpdate)
        #expect(try k.take(result(6), now: now) && !k.needsUpdate && k.snapshot?.kind == .result)
    }

    @Test func aFullDiskBringsNothingOldBack() throws {
        let k = WatchKeeper(file: watchFile)
        k.take(try result(5), now: now)
        watchFile.canSave = false
        k.take(try RecoverySnapshot.cleared(record: 1, number: 6, now: now).encoded(), now: now)
        let restarted = WatchKeeper(file: watchFile)
        restarted.open(now: now)
        #expect(k.snapshot?.kind == .cleared && restarted.snapshot == nil)
    }

    @Test func theScreenNeverShowsAnOldNightAsNew() throws {
        let k = WatchKeeper(file: watchFile)
        #expect(k.page(at: now, in: utc) == .nothing)
        k.take(try result(5), now: now)
        let made = try #require(k.snapshot)
        #expect(k.page(at: now, in: utc) == .result(made) && k.page(at: noon.addingTimeInterval(-1), in: utc) == .result(made))
        // Also before `expire` has run.
        #expect(k.page(at: noon, in: utc) == .nothing)
        let none = RecoverySnapshot(.nothingNew(nil), record: 1, number: 6, healthReadAt: now, now: now)
        k.take(try none.encoded(), now: now)
        #expect(k.page(at: now.addingTimeInterval(3600), in: utc) == .noNewNight(none))
        #expect(k.page(at: at("2026-06-02 00:00"), in: utc) == .nothing, "It says nothing about the next night")
        k.take(try RecoverySnapshot.cleared(record: 1, number: 7, now: now).encoded(), now: now)
        #expect(k.page(at: now, in: utc) == .nothing)
        k.take(Data(#"{"schema":2}"#.utf8), now: now)
        #expect(k.page(at: now, in: utc) == .needsUpdate)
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
