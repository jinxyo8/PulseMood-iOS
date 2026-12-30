import Foundation
@testable import PulseMoodCore
import Testing

@Suite struct RecoveryTests {
    private let first = LocalDay(at("2026-01-01 00:00"), in: utc)
    private var last: LocalDay { first.advanced(by: 100) }

    /// 100 nights that go up and down around the usual, then one night this many spreads away from it. Nil is a missing value.
    private func night(_ hrv: Double? = 0, _ heart: Double? = 0, _ sleep: Double? = 0, nights: Int = 100, from: Int = 100,
                       change: (Int, inout DailyValue) -> Void = { _, _ in }) -> Assessments {
        var values: [DailyValue] = []
        for i in -90...100 {
            for s in Signal.allCases {
                var v = DailyValue(signal: s, day: first.advanced(by: i), value: nil, missing: .noSleep, isIncomplete: false, used: 40, excluded: 0,
                                   sources: [watch.key], watch: .init(chosen: nil, inUse: watch.key), timeZoneId: "UTC", isTimeZoneCertain: true,
                                   utcOffset: 0, hasSleepStages: true, coveredQuarters: 4)
                let special: Double? = switch s { case .overnightHRV: hrv; case .sleepingHeartRate: heart; case .sleepDuration: sleep; default: nil }
                // The spread of -1 and 1 in turn is 1.4826.
                if OvernightRecovery.signals.contains(s), i >= 100 - nights, let z = i == 100 ? special.map({ $0 * 1.4826 }) : i % 2 == 0 ? 1 : -1 {
                    v.value = switch s { case .overnightHRV: exp(4 + z / 10); case .sleepingHeartRate: 60 + 2 * z; default: 420 + 20 * z }
                    v.missing = nil
                }
                change(i, &v)
                values.append(v)
            }
        }
        return Assessments(Baselines(DailyValues(.rebuilt, asOf: at("2030-01-01 00:00"), values: values), first.advanced(by: from)...last, .init()))
    }
    private func recovery(_ a: Assessments, _ p: RecoveryParameters = .init()) throws -> OvernightRecovery {
        try #require(OvernightRecovery(a, last, parameters: p))
    }

    // MARK: The votes

    /// HRV, heart rate, sleep duration: every combination, written out.
    @Test func everyCombination() throws {
        typealias S = OvernightRecovery.State
        let table: [(hrv: Double, heart: Double, others: S, short: S)] = [
            (2, -2, .more, .disagree), (2, 0, .oneSignal, .disagree), (2, 2, .disagree, .disagree),
            (0, -2, .oneSignal, .disagree), (0, 0, .usual, .oneSignal), (0, 2, .oneSignal, .less),
            (-2, -2, .disagree, .disagree), (-2, 0, .oneSignal, .less), (-2, 2, .less, .less),
        ]
        for row in table {
            // Longer sleep, usual sleep and no sleep value at all make no difference to the state.
            for sleep: Double? in [2, 0, nil] {
                let r = try recovery(night(row.hrv, row.heart, sleep))
                #expect(r.state == row.others, "\(row), \(String(describing: sleep))")
                #expect(r.certainty == (sleep == nil ? .medium : .high))
            }
            #expect(try recovery(night(row.hrv, row.heart, -2)).state == row.short, "\(row)")
        }
        let r = try recovery(night(-2, 2, 2))
        #expect(r.findings.map(\.signal) == [.overnightHRV, .sleepingHeartRate, .sleepDuration])
        #expect(r.findings.map(\.direction) == [.clearlyLower, .clearlyHigher, .clearlyHigher])
        #expect(r.findings.map(\.vote) == [.less, .less, nil] && r.findings.allSatisfy(\.obstacles.isEmpty))
        #expect(r.day == last)
    }

    /// An extreme night is still one signal. It doesn't get worse words.
    @Test func oneExtremeSignal() throws {
        #expect(try recovery(night(-9, 0, 0)).state == .oneSignal)
        #expect(try recovery(night(0, 0.9, -0.9)).state == .usual, "Two small changes aren't told")
    }

    @Test func theLimitItselfDoesntCount() throws {
        for signal in OvernightRecovery.signals {
            for sign in [1.0, -1] {
                let z = { (s: Signal) in s == signal ? sign : 0 }
                let a = night(z(.overnightHRV), z(.sleepingHeartRate), z(.sleepDuration))
                let exact = abs(try #require(a.baselines[signal, last]?.comparison?.zScore.value))
                #expect(abs(exact - 1) < 1e-9)
                func direction(_ limit: Double) throws -> OvernightRecovery.Direction? {
                    var p = RecoveryParameters()
                    p.limit = limit
                    return try recovery(a, p).findings.first { $0.signal == signal }?.direction
                }
                #expect(try direction(exact) == .similar)
                #expect(try direction(exact.nextDown) == (sign > 0 ? .clearlyHigher : .clearlyLower))
            }
        }
    }

    // MARK: Enough data

    @Test func hrvAndHeartRateAreNeeded() throws {
        for (hrv, heart, missing) in [(nil, 2, [Signal.overnightHRV]), (-2, nil, [.sleepingHeartRate]), (nil, nil, [.overnightHRV, .sleepingHeartRate])] as [(Double?, Double?, [Signal])] {
            let r = try recovery(night(hrv, heart, -2))
            #expect(r.state == .notEnoughData && r.certainty == .unknown)
            #expect(r.findings.filter { $0.direction == nil }.map(\.signal) == missing)
            // Told once, with the reason of the value itself.
            for f in r.findings { #expect(f.obstacles == (missing.contains(f.signal) ? [.missing(.noSleep)] : [])) }
        }
    }

    @Test func fourteenNightsForAComparison() throws {
        let thirteen = try recovery(night(-2, 2, nights: 13)), fourteen = try recovery(night(-2, 2, nights: 14))
        #expect(thirteen.state == .notEnoughData && thirteen.findings.map(\.obstacles) == .init(repeating: [.unavailable(.insufficientBaseline)], count: 3))
        #expect(fourteen.state == .less && fourteen.certainty == .medium, "An early baseline is Medium")
    }

    /// The change concerns only one signal on the last night, or all of its nights.
    @Test func lowNeverVotesAndNeverBecomesUsual() throws {
        func with(_ signal: Signal, all: Bool = false, _ change: @escaping (inout DailyValue) -> Void) throws -> OvernightRecovery {
            try recovery(night(-2, 2, -2) { i, v in if v.signal == signal, all || i == 100 { change(&v) } })
        }
        let few = try with(.overnightHRV) { $0.used = 2 }
        #expect(few.state == .notEnoughData && few.findings[0].obstacles == [.weakness(.fewHRVReadings)] && few.findings[0].vote == nil)
        let gone = try with(.sleepingHeartRate) { $0.isIncomplete = true }
        #expect(gone.state == .notEnoughData && gone.findings[1].obstacles == [.weakness(.incompleteReplay)])
        // Low confidence is enough too: the night comes from a watch that has hardly made any others.
        let other = try with(.overnightHRV) { $0.watch.inUse = oldWatch.key; $0.sources = [oldWatch.key] }
        #expect(other.state == .notEnoughData && other.findings[0].obstacles == [.weakness(.deviceChange)])
        // No spread at all.
        let flat = try recovery(night(-2, 2) { i, v in if v.signal == .sleepingHeartRate, i >= 0 { v.value = 60 } })
        #expect(flat.state == .notEnoughData && flat.findings[1].obstacles == [.unavailable(.lowDispersion)])
        // An unusable sleep duration leaves the other two.
        let sleep = try with(.sleepDuration) { $0.isIncomplete = true }
        #expect(sleep.state == .less && sleep.certainty == .medium && sleep.findings[2].vote == nil && !sleep.findings[2].obstacles.isEmpty)
    }

    @Test func mediumIsLessCertain() throws {
        for signal in OvernightRecovery.signals {
            let r = try recovery(night(-2, 2) { i, v in if v.signal == signal, i == 100 { v.isTimeZoneCertain = false } })
            #expect(r.state == .less && r.certainty == .medium, "Quality of \(signal)")
            let c = try recovery(night(-2, 2) { i, v in if v.signal == signal, i < 80 { v.value = nil; v.missing = .noSleep } })
            #expect(c.state == .less && c.certainty == .medium, "Confidence of \(signal)")
        }
    }

    // MARK: Only what was there

    @Test func laterNightsChangeNothing() throws {
        let all = night(-2, 2, from: 0) { i, v in if i == 50, v.signal == .overnightHRV { v.value = 90 } }
        let other = night(3, -3, 3, from: 0) { i, v in
            if i == 50, v.signal == .overnightHRV { v.value = 90 }
            if i > 50, v.value != nil { v.value! *= 3 }
        }
        for i in 0...50 { #expect(OvernightRecovery(all, first.advanced(by: i)) == OvernightRecovery(other, first.advanced(by: i))) }
        #expect(OvernightRecovery(all, first.advanced(by: 50))?.state == .oneSignal)
        #expect(OvernightRecovery(all, first.advanced(by: -1)) == nil && OvernightRecovery(all, first.advanced(by: 101)) == nil)
    }

    /// Trends uses ranks for its words and this uses spreads. One may be silent, but they never say the opposite.
    @Test func trendsNeverSaysTheOpposite() throws {
        var seen = Set<String>()
        for step in -30...30 {
            let z = Double(step) / 10
            // Uneven nights, so that ranks and spreads differ in both directions.
            for uneven in [false, true] {
                let a = night(z, z, z) { i, v in if uneven, i < 100, i % 3 == 0, v.value != nil { v.value! *= 1.3 } }
                for f in try recovery(a).findings {
                    let standing = Standing(try #require(a.baselines[f.signal, last]), quality: a[f.signal, last]!.quality, confidence: a[f.signal, last]!.confidence)
                    switch f.direction {
                    case .clearlyHigher: #expect(standing == .higher || standing == .usual)
                    case .clearlyLower: #expect(standing == .lower || standing == .usual)
                    case .similar: #expect(standing == .higher || standing == .lower || standing == .usual)
                    case nil: #expect(standing == .notReliable)
                    }
                    seen.insert("\(f.direction.map(\.rawValue) ?? "none"), \(standing)")
                }
            }
        }
        #expect(seen.contains("clearlyHigher, higher") && seen.contains("similar, higher") && seen.contains("clearlyHigher, usual"), "\(seen.sorted())")
    }

    // MARK: From the record

    @Test func fromTheRecord() throws {
        let start = at("2025-06-01 00:00"), snapshot = SyntheticData.snapshot(days: 120, endingAt: at("2026-05-01 00:00"))
        let h = RecordHistory(info: RecordInfo(startedAt: start), entries: snapshot.records.filter { RecordHistory.used.contains($0.metric) }.map {
            .init(record: $0, firstObservedAt: $0.end.addingTimeInterval(300))
        }, settings: [.init(name: .timeZone, value: "UTC", date: start), .init(name: .firstImport, value: "done", date: start)])
        let end = LocalDay(at("2026-04-30 00:00"), in: utc), days = end.advanced(by: -59)...end
        let a = Assessments(try .rebuilt(h, days: days, now: at("2026-05-01 12:00")))
        let results = (0..<60).compactMap { OvernightRecovery(a, days.lowerBound.advanced(by: $0)) }
        #expect(results.count == 60)
        for r in results {
            #expect((r.state == .notEnoughData) == r.findings.contains { OvernightRecovery.required.contains($0.signal) && $0.direction == nil })
            #expect((r.certainty == .unknown) == (r.state == .notEnoughData))
            #expect(r.findings.allSatisfy { ($0.direction == nil) == !$0.obstacles.isEmpty })
        }
        #expect(results.contains { $0.state != .notEnoughData })
    }
}
