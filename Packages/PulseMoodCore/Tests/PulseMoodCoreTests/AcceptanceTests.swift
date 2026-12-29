import Foundation
import Testing
@testable import PulseMoodCore

/// The TC cases in docs/testing/acceptance-cases.md, one test or more each.
@Suite struct AcceptanceTests {
    @Test("TC-01 No readable data is reported neutrally and never crashes")
    func emptyHealthStore() {
        let r = AuditEngine.run(window("2026-01-01 00:00", "2026-04-01 00:00"))
        #expect(r.availability.count == MetricType.allCases.count)
        #expect(r.availability.allSatisfy { !$0.hasData && $0.missingDayRate == nil })
        #expect(isFinite(r))
        let text = r.markdown(.english)
        #expect(text.contains("No readable data (verify Health permissions or wear history)"))
        #expect(!text.lowercased().contains("not wear"))
        #expect(r.feasibility.allSatisfy { $0.verdict == .defer || $0.verdict == .notViable })
    }

    @Test("TC-01 Days outside the permitted range are not counted as missing")
    func limitedReadAccess() {
        var s = window("2026-01-01 00:00", "2026-01-31 00:00")
        s.readableFrom[.heartRate] = at("2026-01-11 00:00")
        s.quantities = [q(.heartRate, 60, at("2026-01-16 10:00")), q(.heartRate, 60, at("2026-01-20 10:00"))]
        let a = AuditEngine.run(s).availability.first { $0.metric == .heartRate }!
        #expect(a.daysOutsideReadableRange == 10)
        #expect(a.daysBeforeFirstRecord == 5)
        #expect(a.daysInRange == 15)
        #expect(a.coveredDays == 2)
    }

    @Test("TC-02 Overlapping sources collapse to the main watch")
    func deduplication() {
        let t = at("2026-01-02 10:00")
        var s = window("2026-01-01 00:00", "2026-01-04 00:00")
        s.quantities = [
            q(.heartRate, 61, t, nil, phone), q(.heartRate, 60, t.addingTimeInterval(14)),
            q(.heartRate, 62, t.addingTimeInterval(20)),                     // same watch, 6 s later: kept
            q(.heartRate, 70, t.addingTimeInterval(60), nil, thirdParty),    // no watch sample nearby: kept
            q(.stepCount, 100, t, t.addingTimeInterval(600)),
            q(.stepCount, 98, t.addingTimeInterval(30), t.addingTimeInterval(600), phone),
            q(.stepCount, 50, t.addingTimeInterval(900), t.addingTimeInterval(1200), phone),
        ]
        let d = PreparedData(snapshot: s)
        #expect(d.quantities[.heartRate]!.map(\.value) == [60, 62, 70])
        #expect(d.quantities[.stepCount]!.map(\.value) == [100, 50])
        #expect(d.priority.rank(thirdParty) == 2)
        // Input order must not matter.
        var shuffled = s
        shuffled.quantities.reverse()
        #expect(AuditEngine.run(s) == AuditEngine.run(shuffled))
    }

    @Test("TC-02 Two trackers recording the same night count once")
    func sleepDeduplication() {
        var s = window("2026-01-01 00:00", "2026-01-03 00:00")
        s.quantities = [q(.heartRate, 60, at("2026-01-01 12:00"))]
        s.sleep = [night(at("2026-01-01 23:00"), at("2026-01-02 07:00")),
                   night(at("2026-01-01 22:50"), at("2026-01-02 07:10"), stage: .unspecified, source: thirdParty)]
        let d = PreparedData(snapshot: s)
        #expect(d.sleep.main.count == 1)
        #expect(d.sleep.main[0].asleepHours == 8)
    }

    @Test("TC-03 A late night belongs to one wake date")
    func lateNight() {
        var s = window("2026-01-01 00:00", "2026-01-04 00:00")
        s.sleep = [night(at("2026-01-01 23:30"), at("2026-01-02 02:00")),
                   night(at("2026-01-02 02:30"), at("2026-01-02 10:30"))]
        s.quantities = [q(.hrvSDNN, 40, at("2026-01-01 23:50")), q(.hrvSDNN, 60, at("2026-01-02 05:00"))]
        let d = PreparedData(snapshot: s)
        #expect(d.sleep.main.count == 1)
        #expect(d.sleep.main[0].wakeDate.description == "2026-01-02")
        let nights = AuditEngine.nightlyValues(d)
        #expect(nights.count == 1)
        #expect(nights[0].hrvCount == 2)
        #expect(nights[0].medianSDNN == 50)
    }

    @Test("TC-04A One resting heart rate per day after import")
    func restingHeartRateUniqueness() {
        var s = window("2026-01-01 00:00", "2026-01-04 00:00")
        let day = at("2026-01-02 00:01")
        s.quantities = [q(.restingHeartRate, 58, day, at("2026-01-02 12:00")),
                        q(.restingHeartRate, 56, day, at("2026-01-02 23:00")),
                        q(.restingHeartRate, 70, day, at("2026-01-02 23:30"), thirdParty),
                        q(.restingHeartRate, 57, at("2026-01-03 00:01"))]
        let rhr = PreparedData(snapshot: s).quantities[.restingHeartRate]!
        #expect(rhr.map(\.value) == [56, 57])
        #expect(rhr[0].source == watch)
    }

    @Test("TC-04B Insert, repeat, delete and replace")
    func incrementalSync() {
        var ledger = SampleLedger()
        let now = at("2026-01-02 12:00")
        let old = q(.restingHeartRate, 58, at("2026-01-02 00:01"))
        let new = q(.restingHeartRate, 55, at("2026-01-02 00:01"))
        ledger.apply(inserted: [HealthRecord(old)], deleted: [], observedAt: now, zone: utc)
        ledger.apply(inserted: [HealthRecord(old)], deleted: [], observedAt: now.addingTimeInterval(60), zone: utc)
        #expect(ledger.active == [HealthRecord(old)])
        #expect(ledger.entries[old.id]?.firstObservedAt == now)
        ledger.apply(inserted: [HealthRecord(new)], deleted: [old.id], observedAt: now.addingTimeInterval(3600), zone: utc)
        #expect(ledger.active == [HealthRecord(new)])
        #expect(ledger.tombstones.count == 1)
        ledger.apply(inserted: [HealthRecord(new)], deleted: [old.id], observedAt: now.addingTimeInterval(7200), zone: utc)
        #expect(ledger.active == [HealthRecord(new)])
        #expect(ledger.tombstones.count == 1)
    }

    @Test("TC-05 Daylight saving and travel never give negative intervals")
    func timeZones() {
        // US clocks go forward at 02:00 on 2026-03-08; the next night is in Tokyo.
        let ny = "America/New_York", tokyo = "Asia/Tokyo"
        var s = window("2026-03-06 00:00", "2026-03-12 00:00", zone: ny)
        s.sleep = [night(at("2026-03-07 23:00", ny), at("2026-03-08 07:00", ny), zone: ny),
                   night(at("2026-03-09 23:00", tokyo), at("2026-03-10 07:00", tokyo), zone: tokyo)]
        s.quantities = (0..<60).map { q(.hrvSDNN, 40 + Double($0 % 7), at("2026-03-07 22:00", ny).addingTimeInterval(Double($0) * 3600)) }
        let d = PreparedData(snapshot: s)
        #expect(d.sleep.main.map(\.asleepHours) == [7, 8])
        #expect(d.sleep.main.map(\.wakeDate.description) == ["2026-03-08", "2026-03-10"])
        #expect(d.zones.clockHour(d.sleep.main[1].wake) == 7)
        #expect(d.hrv.allSatisfy { ($0.hoursSinceWake ?? 0) >= 0 && ($0.hoursSinceOnset ?? 0) >= 0 })
        #expect(d.zones.startOfDay(LocalDay(at("2026-03-08 12:00", ny), in: TimeZone(identifier: ny)!)) == at("2026-03-08 00:00", ny))
        let r = AuditEngine.run(s)
        #expect(r.cadence.intervalMinutesAll!.p50 == 60)
        #expect(isFinite(r))
    }

    @Test("TC-06 Same input gives byte-identical output")
    func reproducibility() throws {
        let end = at("2026-06-01 00:00")
        let s = SyntheticData.snapshot(days: 120, endingAt: end, seed: 7)
        let first = try AuditEngine.run(s).jsonData()
        var shuffled = s
        shuffled.quantities.shuffle()
        shuffled.sleep.shuffle()
        shuffled.workouts.shuffle()
        #expect(try AuditEngine.run(s).jsonData() == first)
        #expect(try AuditEngine.run(shuffled).jsonData() == first)
        // Saving and reloading the frozen snapshot must not change it either.
        let reloaded = try JSONDecoder().decode(HealthSnapshot.self, from: JSONEncoder().encode(s))
        #expect(try AuditEngine.run(reloaded).jsonData() == first)
    }

    @Test("TC-07 The report holds no identifiers (network silence needs a device)")
    func reportHasNoIdentifiers() throws {
        let s = SyntheticData.snapshot(days: 30, endingAt: at("2026-06-01 00:00"))
        let text = String(decoding: try AuditEngine.run(s).jsonData(), as: UTF8.self)
        #expect(s.quantities.allSatisfy { !text.contains($0.id.uuidString) })
    }

    @Test("TC-08 Ninety nights reach L4 without 120 samples")
    func overnightMaturity() {
        #expect(MaturityTier.overnight(cumulativeNights: 90, nightsInLast90Days: 90) == .l4)
        #expect(MaturityTier.daytime(days: 90, samples: 90) == .l3)
        #expect([6, 7, 13, 14, 29, 30, 59, 60].map { MaturityTier.overnight(cumulativeNights: $0, nightsInLast90Days: $0) }
                == [.l0, .l1, .l1, .l2, .l2, .l3, .l3, .l4])
        #expect(MaturityTier.overnight(cumulativeNights: 200, nightsInLast90Days: 10) == .l1)

        var s = window("2026-01-01 00:00", "2026-04-01 00:00")
        for d in 0..<90 {
            let onset = at("2026-01-01 00:10").addingTimeInterval(Double(d) * 86400)
            s.sleep.append(night(onset, onset.addingTimeInterval(7 * 3600)))
            s.quantities.append(q(.hrvSDNN, 45 + Double(d % 9), onset.addingTimeInterval(3 * 3600)))
        }
        let r = AuditEngine.run(s)
        let overnight = r.maturity.first { $0.context == .overnightSleep }!
        #expect(overnight.validDays == 90)
        #expect(overnight.tier == .l4)
        #expect(r.feasibility.first { $0.feature == .longTermTrend }!.verdict == .go)
    }

    @Test("TC-09 Zero dispersion never divides by zero")
    func zeroDispersion() {
        #expect(RobustScale([3, 3, 3, 3]) == nil)
        #expect(RobustScale([]) == nil)
        // MAD is 0 but the quartiles still differ.
        let mostlySame = [1.0, 1, 1, 1, 1, 2, 2, 2]
        #expect(RobustScale(mostlySame)?.method == .iqr)
        #expect(RobustScale(mostlySame, fallback: .unknown) == nil)

        var s = window("2026-01-01 00:00", "2026-02-01 00:00")
        for d in 0..<30 {
            let onset = at("2026-01-01 00:10").addingTimeInterval(Double(d) * 86400)
            s.sleep.append(night(onset, onset.addingTimeInterval(7 * 3600)))
            s.quantities.append(q(.hrvSDNN, 50, onset.addingTimeInterval(3 * 3600)))
        }
        let r = AuditEngine.run(s)
        #expect(isFinite(r))
        #expect(PreparedData(snapshot: s).hrv.allSatisfy { $0.isValid })
    }

    @Test("TC-10 Overlapping freshness windows merge")
    func overlappingWindows() {
        let start = at("2026-01-01 10:00")
        let waking = IntervalSet([.init(start, start.addingTimeInterval(minutes(300)))])
        let c = AuditEngine.coverage(waking: waking, sampleTimes: [start, start.addingTimeInterval(minutes(30))], minutes: 120)
        #expect(c == 0.5) // 150 of 300 minutes, not 240
        let dense = (0..<300).map { start.addingTimeInterval(minutes(Double($0))) }
        #expect(AuditEngine.coverage(waking: waking, sampleTimes: dense, minutes: 180) == 1)
    }

    @Test("TC-11 A ten-hour gap becomes Unknown and is never filled")
    func staleData() {
        let t = at("2026-01-01 08:00")
        func tier(_ m: Double) -> Freshness { Freshness(sampleTime: t, now: t.addingTimeInterval(minutes(m))) }
        #expect([30, 31, 90, 91, 180, 181, 600].map { tier($0).tier } == [.high, .medium, .medium, .low, .low, .unknown, .unknown])
        #expect(tier(600).reason == "data_stale")
        let waking = IntervalSet([.init(t, t.addingTimeInterval(minutes(600)))])
        #expect(AuditEngine.coverage(waking: waking, sampleTimes: [t], minutes: 180) == 0.3)
    }

    @Test("TC-12 A workout that syncs late re-flags earlier HRV")
    func lateWorkout() {
        var s = window("2026-01-01 00:00", "2026-01-03 00:00")
        s.quantities = [q(.hrvSDNN, 40, at("2026-01-01 15:00")), q(.hrvSDNN, 40, at("2026-01-01 15:31"))]
        #expect(PreparedData(snapshot: s).hrv.allSatisfy { $0.isValid })
        s.workouts = [.init(activity: "running", start: at("2026-01-01 13:00"), end: at("2026-01-01 14:00"), source: watch)]
        let after = PreparedData(snapshot: s).hrv
        #expect(after[0].flags == [.postWorkoutWindow])
        #expect(after[0].context == .postWorkoutRecovery)
        #expect(after[1].isValid) // 91 minutes: outside the window
    }

    @Test("TC-13 Importing history sends no notifications")
    func bulkImport() {
        let now = at("2026-06-01 00:00")
        let s = SyntheticData.snapshot(days: 90, endingAt: at("2026-05-31 00:00"))
        #expect(s.quantities.count > 10_000)
        #expect(s.quantities.allSatisfy { !BackfillGuard.mayNotify(measuredAt: $0.start, firstObservedAt: now) })
        #expect(BackfillGuard.mayNotify(measuredAt: now, firstObservedAt: now.addingTimeInterval(minutes(180))))
        #expect(!BackfillGuard.mayNotify(measuredAt: now, firstObservedAt: now.addingTimeInterval(minutes(181))))
    }

    @Test("TC-14 A deleted sample takes its derived records with it")
    func deletion() throws {
        var ledger = SampleLedger()
        let seen = at("2026-01-02 12:00"), removed = at("2026-01-05 12:00")
        let a = q(.hrvSDNN, 41.25, at("2026-01-02 10:00")), b = q(.hrvSDNN, 50, at("2026-01-04 10:00"))
        ledger.apply(inserted: [HealthRecord(a), HealthRecord(b)], deleted: [], observedAt: seen, zone: utc)
        let fromA = UUID(), fromB = UUID()
        ledger.recordDerived(fromA, from: [a.id, b.id])
        ledger.recordDerived(fromB, from: [b.id])
        #expect(ledger.apply(inserted: [], deleted: [a.id], observedAt: removed, zone: utc) == [fromA])
        #expect(ledger.derivedIDs == [fromB])
        #expect(ledger.active == [HealthRecord(b)])

        let marker = String(decoding: try JSONEncoder().encode(ledger.tombstones), as: UTF8.self)
        #expect(!marker.contains("41.25") && !marker.contains(a.id.uuidString))

        let day2 = LocalDay(a.start, in: utc), day4 = LocalDay(b.start, in: utc)
        let before = removed.addingTimeInterval(-3600)
        #expect(ledger.replay(asOf: before, days: day2...day2, zone: utc).status == .incomplete(reason: "incomplete_replay (data purged)"))
        #expect(ledger.replay(asOf: before, days: day4...day4, zone: utc).status == .complete)
        #expect(ledger.replay(asOf: removed, days: day2...day2, zone: utc).status == .complete)
        #expect(ledger.replay(asOf: seen.addingTimeInterval(-1), days: day2...day4, zone: utc).records.isEmpty)
    }

    @Test("TC-15 New watch model or OS version is flagged")
    func deviceChange() {
        var updated = watch
        updated.osVersion = "26.1"
        let samples = [q(.hrvSDNN, 40, at("2026-01-01 10:00"), nil, oldWatch), q(.hrvSDNN, 40, at("2026-02-01 10:00")),
                       q(.hrvSDNN, 40, at("2026-02-02 10:00")), q(.hrvSDNN, 40, at("2026-03-01 10:00"), nil, updated),
                       q(.stepCount, 40, at("2026-03-02 10:00"), nil, phone)]
        let events = DeviceEnvironmentRecord.detect(in: samples)
        #expect(events.map(\.watchModel) == ["Watch4,1", "Watch7,5", "Watch7,5"])
        #expect(events.map(\.needsComparabilityReview) == [false, true, true])
    }
}
