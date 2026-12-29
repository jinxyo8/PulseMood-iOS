import Foundation
@testable import PulseMoodCore
import Testing

@Suite struct WatchChoiceTests {
    private let start = at("2026-03-01 12:00")
    private func note(_ name: SettingChange.Name, _ value: String, hour: Double) -> SettingChange {
        SettingChange(name: name, value: value, date: start.addingTimeInterval(hour * 3600))
    }
    private func choice(_ log: [SettingChange], hour: Double) -> WatchChoice {
        WatchChoice(asOf: start.addingTimeInterval(hour * 3600), in: log)
    }

    /// The old watch stopped a week before the new one.
    private var bothWatches: HealthSnapshot {
        var s = window("2026-03-01 00:00", "2026-03-15 00:00")
        s.quantities = [q(.heartRate, 60, at("2026-03-02 10:00"), nil, oldWatch), q(.heartRate, 61, at("2026-03-07 10:00"), nil, oldWatch),
                        q(.heartRate, 70, at("2026-03-02 10:00")), q(.heartRate, 71, at("2026-03-14 10:00")),
                        q(.stepCount, 90, at("2026-03-14 11:00"), at("2026-03-14 11:10"), phone)]
        return s
    }
    private func report(_ s: HealthSnapshot, _ key: String?) -> AuditReport {
        var p = AuditParameters()
        p.primaryWatchKey = key
        return AuditEngine.run(s, parameters: p)
    }

    @Test func automaticThenChosenThenAutomatic() {
        let log = [note(.mainWatch, watch.key, hour: 0), note(.mainWatchChoice, WatchChoice.chosen(oldWatch.key).note, hour: 2),
                   note(.mainWatch, watch.key, hour: 3), note(.mainWatchChoice, WatchChoice.automatic.note, hour: 5)]
        #expect(choice(log, hour: 1) == .automatic, "A later choice doesn't reach back")
        #expect(choice(log, hour: 2) == .chosen(oldWatch.key), "It counts from the moment it was made")
        #expect(choice(log, hour: 4) == .chosen(oldWatch.key), "Another watch in use doesn't undo it")
        #expect(choice(log, hour: 5) == .automatic)
    }

    @Test func notesFromBeforeCountAsAutomatic() {
        #expect(choice([], hour: 9) == .automatic)
        #expect(choice([note(.mainWatch, oldWatch.key, hour: 0)], hour: 9) == .automatic)
    }

    /// A failed save must not lose the first of two choices.
    @Test func everyUnsavedChoiceKeepsItsTime() {
        var unsaved = UnsavedChoices()
        unsaved.add(.chosen("a"), at: start)
        let first = unsaved.changes
        unsaved.add(.chosen("b"), at: start.addingTimeInterval(300))
        let log = SettingChange.missing(from: [note(.mainWatch, "a", hour: -1)], of: unsaved.changes)
        #expect(choice(log, hour: -0.5) == .automatic)
        #expect(choice(log, hour: 0.05) == .chosen("a"))
        #expect(choice(log, hour: 0.1) == .chosen("b"))
        // One made while the first was being saved stays.
        unsaved.remove(first)
        #expect(unsaved.changes.map(\.value) == ["b"])
        // Saving the same again adds nothing, although the first one differs from the latest.
        #expect(log.filter { $0.name == .mainWatchChoice }.count == 2)
        #expect(SettingChange.missing(from: log, of: log).isEmpty)
    }

    @Test func aTimeWithoutAnyWatchIsNoted() {
        func inUse(_ s: HealthSnapshot) -> WatchInUse { WatchInUse(report(s, nil)) }
        var onlyPhone = bothWatches, onlyOld = bothWatches
        onlyPhone.quantities.removeAll { $0.source.isAppleWatchHardware }
        onlyOld.quantities.removeAll { $0.source == watch }
        let days = [onlyOld, onlyPhone, bothWatches].enumerated().map { day, s in
            note(.mainWatch, inUse(s).note!, hour: Double(day) * 24)
        }
        let log = SettingChange.missing(from: [], of: days)
        #expect(log.count == 3)
        func at(_ hour: Double) -> WatchInUse { WatchInUse(asOf: start.addingTimeInterval(hour * 3600), in: log) }
        #expect(at(-1) == .unknown && WatchInUse.unknown.note == nil)
        #expect(at(1) == .watch(oldWatch.key) && at(30) == .noWatch && at(50) == .watch(watch.key))
    }

    @Test func startingZone() {
        let sure = StartingZone(startedAt: start, log: [note(.timeZone, "Asia/Tokyo", hour: 0), note(.timeZone, "UTC", hour: 5)])
        #expect(sure.identifier == "Asia/Tokyo" && sure.isCertain)
        // A record from before the zone was saved with it.
        let late = StartingZone(startedAt: start, log: [note(.mainWatch, "a", hour: 0), note(.timeZone, "Asia/Tokyo", hour: 0.01)])
        #expect(late.identifier == "Asia/Tokyo" && !late.isCertain)
        let none = StartingZone(startedAt: start, log: [])
        #expect(none.identifier == "UTC" && !none.isCertain)
    }

    @Test func chosenWatchWithDataIsUsed() {
        let r = report(bothWatches, oldWatch.key)
        #expect(r.mainWatch?.key == oldWatch.key && r.isMainWatchChosen && r.chosenWatchWithoutData == nil)
        let automatic = report(bothWatches, nil)
        #expect(automatic.mainWatch?.key == watch.key && !automatic.isMainWatchChosen && automatic.chosenWatchWithoutData == nil)
    }

    @Test func chosenWatchWithoutDataIsNamedAndReplaced() {
        var s = bothWatches
        s.quantities.removeAll { $0.source == oldWatch }
        let r = report(s, oldWatch.key)
        #expect(r.chosenWatchWithoutData == "Watch4,1" && r.mainWatch?.key == watch.key)
        #expect(r.parameters.primaryWatchKey == oldWatch.key, "The choice itself stays")
        #expect(r.markdown(.english).contains("The chosen main watch, Watch4,1, has no data in this period."))
        // Same numbers as without a choice.
        #expect(r.availability == report(s, nil).availability && r.nights == report(s, nil).nights)

        s.quantities.removeAll { $0.source.isAppleWatchHardware }
        #expect(report(s, oldWatch.key).mainWatch == nil && report(s, oldWatch.key).chosenWatchWithoutData == "Watch4,1")
    }

    /// Sleep alone is enough to keep using the chosen watch.
    @Test func aWatchWithOnlySleepHasData() {
        var s = window("2026-03-01 00:00", "2026-03-15 00:00")
        s.quantities = [q(.heartRate, 70, at("2026-03-14 10:00"))]
        s.sleep = [night(at("2026-03-02 00:00"), at("2026-03-02 07:00"), source: oldWatch)]
        #expect(report(s, oldWatch.key).mainWatch?.key == oldWatch.key)
    }

    @Test func equallyRecentWatchesDontDependOnOrder() {
        var s = window("2026-03-01 00:00", "2026-03-15 00:00")
        s.quantities = [q(.heartRate, 60, at("2026-03-02 10:00"), nil, oldWatch), q(.heartRate, 70, at("2026-03-02 10:00"))]
        let first = report(s, nil).mainWatch?.key
        s.quantities.reverse()
        #expect(first != nil && report(s, nil).mainWatch?.key == first)
    }
}
