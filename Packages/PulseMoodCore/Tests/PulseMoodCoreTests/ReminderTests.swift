import Foundation
@testable import PulseMoodCore
import Testing

@MainActor @Suite struct ReminderTests {
    private final class Center: ReminderCenter {
        var state = ReminderKeeper.Permission.notAsked
        var answer = true
        var asked = 0
        var waiting: [ReminderPlan.Request] = []
        var delivered = 0
        var fails = false
        var duringTheQuestion: (() async -> Void)?
        func permission() async -> ReminderKeeper.Permission { await Task.yield(); return state }
        func ask() async -> Bool {
            asked += 1
            await duringTheQuestion?()
            if state == .notAsked { state = answer ? .allowed : .denied }
            return state == .allowed
        }
        func add(_ request: ReminderPlan.Request) async throws {
            await Task.yield()
            if fails { throw CocoaError(.featureUnsupported) }
            waiting.append(request)
        }
        /// How often it takes no notice, as the iPhone may for a moment.
        var isDeaf = 0
        func removeAll() async {
            await Task.yield()
            if isDeaf > 0 { isDeaf -= 1 } else { (waiting, delivered) = ([], 0) }
        }
        func remaining() async -> Int { waiting.count + delivered }
    }
    private let zone = TimeZone(identifier: "America/Los_Angeles")!
    private func at(_ text: String) -> Date { PulseMoodCoreTests.at(text, zone.identifier) }
    private func plan(_ hour: Int = 15, _ minute: Int = 0, _ days: Set<Int> = Set(1...7)) -> ReminderPlan {
        var p = ReminderPlan()
        (p.isOn, p.hour, p.minute, p.weekdays) = (true, hour, minute, days)
        return p
    }

    // MARK: Which moments

    @Test func oneForEachDayAndNonePast() {
        let before = plan().requests(after: at("2026-06-01 14:59"), in: zone), after = plan().requests(after: at("2026-06-01 15:00"), in: zone)
        #expect(before.count == 28 && before.first?.id == "breathe-2026-06-01" && after.count == 27 && after.first?.id == "breathe-2026-06-02")
        #expect(Set(before.map(\.id)).count == 28)
        #expect(before.allSatisfy { $0.time.hour == 15 && $0.time.minute == 0 && $0.time.timeZone == nil && $0.time.calendar == nil })
        // 2026-06-01 is a Monday.
        #expect(plan(8, 0, [2]).requests(after: at("2026-06-01 09:00"), in: zone).map(\.id) == ["breathe-2026-06-08", "breathe-2026-06-15", "breathe-2026-06-22"])
        #expect(plan(8, 0, []).requests(after: .now, in: zone).isEmpty && ReminderPlan().requests(after: .now, in: zone).isEmpty)
        var paused = plan()
        paused.pausedDay = LocalDay(at("2026-06-01 09:00"), in: zone)
        #expect(paused.requests(after: at("2026-06-01 09:00"), in: zone).map(\.id) == after.map(\.id))
    }

    /// The hour that doesn't exist, the one that comes twice, and a place where midnight doesn't exist.
    @Test func clockChanges() {
        for (time, zoneName) in [("2026-03-07 12:00", "America/Los_Angeles"), ("2026-10-31 12:00", "America/Los_Angeles"), ("2026-09-04 12:00", "America/Santiago")] {
            let zone = TimeZone(identifier: zoneName)!
            for (hour, minute) in [(0, 0), (1, 30), (2, 30), (23, 59)] {
                let all = plan(hour, minute).requests(after: PulseMoodCoreTests.at(time, zoneName), in: zone)
                #expect(all.count == (hour == 23 ? 28 : 27) && Set(all.map(\.id)).count == all.count)
                #expect(all.allSatisfy { $0.time.hour == hour && $0.time.minute == minute })
            }
        }
    }

    // MARK: Keeping them

    @Test func nothingBeforeItIsTurnedOn() async {
        let c = Center(), k = ReminderKeeper(.init(), center: c) { _ in }
        await k.refresh()
        await k.change(hour: 9, minute: 0, weekdays: [2])
        #expect(c.asked == 0 && c.waiting.isEmpty)
        await k.turnOn()
        #expect(c.asked == 1 && !c.waiting.isEmpty && c.waiting.allSatisfy { $0.time.hour == 9 })
    }

    @Test func turningOffAndDeletingRemoveEverything() async {
        var saved = ReminderPlan()
        for deletes in [true, false] {
            let c = Center(), k = ReminderKeeper(plan(9), center: c) { saved = $0 }
            c.state = .allowed
            await k.refresh()
            c.delivered = 2
            if deletes { #expect(await k.deleteAll()) } else { await k.turnOff() }
            #expect(c.waiting.isEmpty && c.delivered == 0 && !k.plan.isOn && !saved.isOn && saved.hour == (deletes ? 15 : 9))
        }
    }

    /// The app was ended after "off" was saved and before the iPhone had removed them. The iPhone keeps them, so the next start has to.
    @Test(arguments: [ReminderKeeper.Permission.allowed, .denied, .notAsked]) func endedWhileTurningOff(state: ReminderKeeper.Permission) async throws {
        let c = Center()
        c.state = .allowed
        await ReminderKeeper(plan(), center: c) { _ in }.refresh()
        c.delivered = 1
        c.state = state
        #expect(c.waiting.count >= 27)
        var off = plan()
        off.isOn = false
        let next = ReminderKeeper(off, center: c) { _ in }
        await next.refresh()
        #expect(c.waiting.isEmpty && c.delivered == 0 && c.asked == 0 && !next.isBlocked)
    }

    /// Removing is looked at and repeated. If it never works, deleting isn't done.
    @Test func removingTakesAMoment() async {
        let c = Center(), k = ReminderKeeper(plan(), center: c) { _ in }
        c.state = .allowed
        await k.refresh()
        c.isDeaf = 2
        await k.turnOff()
        #expect(c.waiting.isEmpty && !k.hasFailed && k.hasSettings == false)
        await k.turnOn()
        #expect(k.hasSettings)
        c.isDeaf = 100
        #expect(await !k.deleteAll() && !c.waiting.isEmpty)
        c.isDeaf = 0
        #expect(await k.deleteAll() && c.waiting.isEmpty && !k.hasSettings)
    }

    @Test func permission() async {
        let c = Center(), k = ReminderKeeper(.init(), center: c) { _ in }
        c.answer = false
        await k.turnOn()
        #expect(!k.plan.isOn && k.isBlocked && c.waiting.isEmpty)
        // Allowed in Settings later, then taken away again.
        c.state = .allowed
        await k.turnOn()
        #expect(k.plan.isOn && !k.isBlocked && !c.waiting.isEmpty)
        c.state = .denied
        await k.refresh()
        #expect(k.plan.isOn && k.isBlocked && c.waiting.isEmpty)
        c.state = .allowed
        await k.refresh()
        #expect(!k.isBlocked && !c.waiting.isEmpty)
    }

    /// The wheel for the time sends many changes. Only the last one counts, and none is planned twice.
    @Test func quickChanges() async {
        let c = Center(), k = ReminderKeeper(plan(), center: c) { _ in }
        c.state = .allowed
        let changes = (0..<10).map { minute in Task { await k.change(hour: 9, minute: minute, weekdays: Set(1...7)) } }
        for change in changes { await change.value }
        #expect(Set(c.waiting.map(\.time.minute)) == [k.plan.minute] && Set(c.waiting.map(\.id)).count == c.waiting.count)
        let on = Task { await k.refresh() }, off = Task { await k.turnOff() }
        _ = await (on.value, off.value)
        #expect(c.waiting.isEmpty)
    }

    @Test func turnedOffWhileTheQuestionIsOpen() async {
        let c = Center(), k = ReminderKeeper(.init(), center: c) { _ in }
        c.duringTheQuestion = { _ = await k.deleteAll() }
        await k.turnOn()
        #expect(!k.plan.isOn && c.waiting.isEmpty)
    }

    @Test func aFailureIsShown() async {
        let c = Center(), k = ReminderKeeper(plan(), center: c) { _ in }
        (c.state, c.fails) = (.allowed, true)
        await k.refresh()
        #expect(k.hasFailed)
        c.fails = false
        await k.refresh()
        #expect(!k.hasFailed && !c.waiting.isEmpty)
    }
}
