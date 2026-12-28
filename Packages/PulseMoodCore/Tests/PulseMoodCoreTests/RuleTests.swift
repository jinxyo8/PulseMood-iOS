import Foundation
import Testing
@testable import PulseMoodCore

@Suite struct RuleTests {
    @Test func statisticsMatchKnownValues() {
        #expect(Stats.quantile([1, 2, 3, 4], 0.25) == 1.75)
        #expect(Stats.median([5, 1, 3]) == 3)
        #expect(Stats.mad([1, 1, 2, 2, 4, 6, 9]) == 1)
        #expect(Stats.percentileRank(of: 2, in: [1, 2, 3, 4]) == 50)
        #expect(Stats.skewness([1, 2, 3])! == 0)
        #expect(Stats.median([]) == nil)
        let z = RobustScale([1, 2, 3, 4, 5])!
        #expect(abs(z.z(5) - 2 / 1.4826) < 1e-12)
    }

    @Test func localDayFormatsRealDates() {
        #expect(LocalDay(number: 0).description == "1970-01-01")
        #expect(LocalDay(at("2028-02-29 12:00"), in: utc).description == "2028-02-29")
        #expect(LocalDay(at("2026-12-31 23:59"), in: utc).description == "2026-12-31")
        #expect(LocalDay(number: -1).description == "1969-12-31")
    }

    @Test func intervalSetArithmetic() {
        func s(_ pairs: (Double, Double)...) -> IntervalSet {
            IntervalSet(pairs.map { .init(Date(timeIntervalSince1970: $0.0), Date(timeIntervalSince1970: $0.1)) })
        }
        #expect(s((0, 10), (5, 20), (30, 40)).duration == 30)
        #expect(s((0, 100)).subtracting(s((10, 20), (90, 120))) == s((0, 10), (20, 90)))
        #expect(s((0, 10), (20, 30)).subtracting(s((5, 25))) == s((0, 5), (25, 30)))
        #expect(s((0, 10), (20, 30)).intersection(s((5, 25))) == s((5, 10), (20, 25)))
        #expect(!s((0, 10)).contains(Date(timeIntervalSince1970: 10)))
        #expect(s((0, 10), (20, 30)).overlap(Date(timeIntervalSince1970: 5), Date(timeIntervalSince1970: 22)) == 7)
    }

    /// One ordinary day: asleep 23:00–07:00, then awake until 23:00.
    private func ordinaryDay() -> HealthSnapshot {
        var s = window("2026-01-01 00:00", "2026-01-04 00:00")
        s.sleep = [night(at("2026-01-01 23:00"), at("2026-01-02 07:00")), night(at("2026-01-03 01:30"), at("2026-01-03 09:00"))]
        s.quantities.append(q(.stepCount, 10, at("2026-01-02 07:00"), at("2026-01-02 07:10")))
        var t = at("2026-01-02 07:00")
        while t < at("2026-01-03 01:30") { s.quantities.append(q(.heartRate, 65, t)); t += 300 }
        return s
    }

    @Test(arguments: [
        ("2026-01-02 03:00", ContextBucket.overnightSleep), ("2026-01-02 07:30", .postWake),
        ("2026-01-02 10:00", .morningSedentary), ("2026-01-02 12:00", .afternoonSedentary),
        ("2026-01-02 17:00", .eveningSedentary), ("2026-01-03 00:45", .eveningSedentary),
    ])
    func contextBuckets(time: String, expected: ContextBucket) {
        var s = ordinaryDay()
        s.quantities.append(q(.hrvSDNN, 45, at(time)))
        let h = PreparedData(snapshot: s).hrv[0]
        #expect(h.context == expected)
        #expect(h.day.description == "2026-01-02")
    }

    @Test func movementRemovesTheRestingContext() {
        var s = ordinaryDay()
        s.quantities.append(q(.hrvSDNN, 45, at("2026-01-02 10:00")))
        s.quantities.append(q(.stepCount, 200, at("2026-01-02 09:50"), at("2026-01-02 09:55")))
        let h = PreparedData(snapshot: s).hrv[0]
        #expect(h.context == nil && h.sedentaryHR == nil)
    }

    @Test func partlyOverlappingStepsArePartlyCounted() {
        let steps = [q(.stepCount, 60, at("2026-01-02 09:00"), at("2026-01-02 10:00"))]
        let e = SedentaryEvaluator(steps: steps, heartRate: [], workouts: .init([]), parameters: .init())
        #expect(abs(e.stepsBefore(at("2026-01-02 10:00")) - 15) < 1e-9)
        #expect(abs(e.stepsBefore(at("2026-01-02 10:10")) - 5) < 1e-9)
    }

    @Test func mindfulSessionsAreConfoundersUnlessConfirmed() {
        var s = ordinaryDay()
        s.quantities.append(q(.hrvSDNN, 90, at("2026-01-02 10:00"), at("2026-01-02 10:01")))
        s.mindful = [.init(start: at("2026-01-02 09:55"), end: at("2026-01-02 10:05"), source: watch)]
        #expect(PreparedData(snapshot: s).hrv[0].flags == [.potentialConfounder])
        s.mindful[0].isConfirmedPacedBreathing = true
        #expect(PreparedData(snapshot: s).hrv[0].flags == [.activeBreathing])
    }

    @Test func impossibleReadingsAreSuspect() {
        var s = ordinaryDay()
        s.quantities += [q(.hrvSDNN, 4.9, at("2026-01-02 10:00")), q(.hrvSDNN, 301, at("2026-01-02 11:00")), q(.hrvSDNN, 5, at("2026-01-02 11:30"))]
        #expect(PreparedData(snapshot: s).hrv.map { $0.flags.contains(.artifactSuspect) } == [true, true, false])
    }

    @Test(arguments: [(80.0, true), (50.0, false)])
    func upperSpikeNeedsALowHeartRate(spikeHR: Double, suspect: Bool) {
        var s = window("2026-01-01 00:00", "2026-02-01 00:00")
        for d in 0..<30 {
            let onset = at("2026-01-01 00:10").addingTimeInterval(Double(d) * 86400), t = onset.addingTimeInterval(3 * 3600)
            s.sleep.append(night(onset, onset.addingTimeInterval(7 * 3600)))
            s.quantities.append(q(.hrvSDNN, d == 20 ? 250 : 45 + Double(d % 5), t))
            s.quantities.append(q(.heartRate, d == 20 ? spikeHR : 60, t.addingTimeInterval(-60)))
        }
        let spike = PreparedData(snapshot: s).hrv.first { $0.sdnn == 250 }!
        #expect(spike.flags.contains(.artifactSuspect) == suspect)
    }

    @Test func aSingleRecordOfAnyKindMakesASnapshotNonEmpty() {
        let blank = window("2026-01-01 00:00", "2026-01-02 00:00"), t = at("2026-01-01 10:00")
        #expect(blank.isEmpty)
        var s = blank
        s.quantities = [q(.heartRate, 60, t)]
        #expect(!s.isEmpty)
        s = blank
        s.sleep = [night(t, t.addingTimeInterval(60))]
        #expect(!s.isEmpty)
        s = blank
        s.workouts = [.init(activity: "running", start: t, end: t, source: watch)]
        #expect(!s.isEmpty)
        s = blank
        s.mindful = [.init(start: t, end: t, source: watch)]
        #expect(!s.isEmpty)
    }

    @Test func napsAreNotNightsAndNotWakingTime() {
        var s = ordinaryDay()
        s.sleep.append(night(at("2026-01-02 14:00"), at("2026-01-02 14:40")))
        let d = PreparedData(snapshot: s)
        #expect(d.sleep.main.count == 2 && d.sleep.other.count == 1)
        #expect(abs(d.sleep.wakingDays()[0].waking.duration / 3600 - (18.5 - 40.0 / 60)) < 1e-9)
    }

    @Test func aMissedNightMakesTheDayUnreliable() {
        var s = window("2026-01-01 00:00", "2026-01-06 00:00")
        for d in [1, 2, 4, 5] { s.sleep.append(night(at("2026-01-0\(d) 00:30"), at("2026-01-0\(d) 08:00"))) }
        s.quantities = [q(.hrvSDNN, 40, at("2026-01-02 12:00"))]
        let c = AuditEngine.run(s).coverage
        #expect(c.reliableDays == 2)   // the 1st and the 4th
        #expect(c.unreliableDays == 2) // the 2nd and the 3rd; the 5th is the window's last day
    }

    @Test func dayShiftSleepIsReportedNotHidden() {
        var s = window("2026-01-01 00:00", "2026-01-03 00:00")
        s.sleep = [night(at("2026-01-01 09:00"), at("2026-01-01 16:30"))]
        let r = AuditEngine.run(s)
        #expect(r.nights.nightsWithSleep == 0)
        #expect(r.nights.longSleepsOutsideWakeWindow == 1)
    }

    @Test func recoveryFitFindsTheTimeConstant() {
        let points = stride(from: 2.0, to: 240, by: 4).map { (x: $0, y: -0.6 * exp(-$0 / 30)) }
        #expect(AuditEngine.fitRecovery(points) == 30)
        #expect(AuditEngine.fitRecovery(points.map { ($0.x, 0) }) == nil)
        #expect(AuditEngine.fitRecovery(Array(points.prefix(10))) == nil)
    }

    @Test func theBetterTimeCoordinateWins() {
        // HRV depends only on time since waking, and wake time varies a lot.
        var s = window("2026-01-01 00:00", "2026-03-02 00:00")
        for d in 0..<60 {
            let wake = at("2026-01-01 05:00").addingTimeInterval(Double(d) * 86400 + Double(d * 37 % 60) * 300)
            s.sleep.append(night(wake.addingTimeInterval(-Double(4 + d % 4) * 3600), wake))
            for h in [2.5, 4.5, 6.5, 8.5] {
                let t = wake.addingTimeInterval(h * 3600)
                s.quantities += [q(.hrvSDNN, 30 + 5 * h, t), q(.heartRate, 60, t.addingTimeInterval(-60)), q(.heartRate, 60, t.addingTimeInterval(-120))]
            }
        }
        s.quantities.append(q(.stepCount, 5, at("2026-01-01 12:00"), at("2026-01-01 12:05")))
        #expect(AuditEngine.run(s).coordinates.best == .sinceWake)
    }

    @Test func aTinyDifferenceDoesNotChangeTheCoordinate() {
        let r = AuditEngine.run(SyntheticData.snapshot(days: 120, endingAt: at("2026-06-01 00:00")))
        #expect(r.coordinates.sampleCount >= 60)
        #expect(r.recommendation.primaryCoordinate == .localClock)
    }

    @Test func wristTemperatureCountsOnTheWakeDay() {
        var s = window("2026-01-01 00:00", "2026-01-04 00:00")
        s.quantities = [q(.wristTemperature, 35, at("2026-01-01 23:00"), at("2026-01-02 07:00")),
                        q(.wristTemperature, 35, at("2026-01-03 00:30"), at("2026-01-03 07:00"))]
        let a = AuditEngine.run(s).availability.first { $0.metric == .wristTemperature }!
        #expect(a.firstSampleDay == "2026-01-02" && a.coveredDays == 2 && a.missingDayRate == 0)
    }

    @Test func multiSignalFallsBackToTwoSignals() {
        var s = window("2026-01-01 00:00", "2026-01-11 00:00")
        for d in 0..<10 {
            let onset = at("2026-01-01 00:10").addingTimeInterval(Double(d) * 86400)
            s.sleep.append(night(onset, onset.addingTimeInterval(7 * 3600)))
            s.quantities += [q(.hrvSDNN, 45, onset.addingTimeInterval(3600)), q(.heartRate, 55, onset.addingTimeInterval(3600))]
        }
        func verdict() -> FeasibilityRow.Verdict { AuditEngine.run(s).feasibility.first { $0.feature == .overnightMultiSignal }!.verdict }
        #expect(verdict() == .partial)
        s.quantities += s.sleep.map { q(.respiratoryRate, 14, $0.start.addingTimeInterval(600)) }
        #expect(verdict() == .go)
    }

    @Test func fullYearRunsAndRendersInBothLanguages() {
        let r = AuditEngine.run(SyntheticData.snapshot(days: 365, endingAt: at("2026-06-01 00:00")))
        #expect(isFinite(r))
        #expect(r.workoutImpact.isPersonalized)
        #expect(r.coverage.rows.allSatisfy { ($0.effective ?? 2) <= ($0.raw ?? 0) && ($0.raw ?? 2) <= 1 })
        #expect(zip(r.coverage.rows, r.coverage.rows.dropFirst()).allSatisfy { $0.raw! <= $1.raw! })
        #expect(r.feasibility.last?.verdict == .notViable)
        #expect(r.markdown(.english).contains("Go / No-Go"))
        #expect(r.markdown(.chinese).contains("可行性结论"))
    }
}
