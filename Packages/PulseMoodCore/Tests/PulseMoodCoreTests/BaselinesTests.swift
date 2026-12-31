import Foundation
@testable import PulseMoodCore
import Testing

/// Made-up values for one signal, day after day. The last one belongs to the day that is looked at.
@Suite struct BaselinesTests {
    private let first = LocalDay(at("2026-01-01 00:00"), in: utc)
    private let end = at("2030-01-01 00:00")

    /// The other signals have no values. A value of nil is a missing day.
    private func daily(_ signal: Signal, _ x: [Double?], mode: DailyValues.Mode = .rebuilt,
                       change: (Int, inout DailyValue) -> Void = { _, _ in }) -> DailyValues {
        // Empty days in front, so that every window exists.
        let all = [Double?](repeating: nil, count: 90) + x
        return DailyValues(mode, asOf: end, values: all.enumerated().flatMap { i, x in
            Signal.allCases.map { s in
                var v = DailyValue(signal: s, day: first.advanced(by: i - 90), value: s == signal ? x : nil,
                                   missing: s == signal && x != nil ? nil : .noSleep, isIncomplete: false, used: 1, excluded: 0,
                                   sources: [watch.key], watch: .init(chosen: nil, inUse: watch.key), timeZoneId: "UTC", isTimeZoneCertain: true)
                if s == signal, i >= 90 { change(i - 90, &v) }
                return v
            }
        })
    }
    private func last(_ signal: Signal, _ x: [Double?], mode: DailyValues.Mode = .rebuilt,
                      change: (Int, inout DailyValue) -> Void = { _, _ in }) throws -> Baseline {
        let day = first.advanced(by: x.count - 1)
        return try #require(Baselines(daily(signal, x, mode: mode, change: change), day...day, .init())[signal, day])
    }
    /// 55, 56, 57 and so on, five in turn.
    private func varied(_ count: Int) -> [Double?] { (0..<count).map { 55 + Double($0 % 5) } }
    private func gaps(_ count: Int) -> [Double?] { .init(repeating: nil, count: count) }

    // MARK: How many are needed

    @Test func medianLimits() throws {
        for (count, isEnough) in [(3, false), (4, true)] {
            let young = try last(.restingHeartRate, varied(count) + [60]).week
            #expect((young.median.value != nil) == isEnough && young.used == count && young.missing == 7 - count)
            #expect(young.median.reasons == (isEnough ? [] : [.insufficientBaseline]))
            let sparse = try last(.restingHeartRate, varied(60) + gaps(7 - count) + varied(count) + [60]).week
            #expect(sparse.median.reasons == (isEnough ? [] : [.sparseWindow]), "There were enough before")
        }
        for (count, isEnough) in [(29, false), (30, true)] {
            #expect(try (last(.sleepDuration, varied(count) + [400]).quarter.median.value != nil) == isEnough)
        }
        #expect(try last(.restingHeartRate, [60, 50, 55, 70, 65, 99]).week.median == .value(60))
    }

    @Test func comparisonLimits() throws {
        for signal in [Signal.overnightHRV, .sleepingHeartRate, .restingHeartRate, .sleepDuration] {
            // Steps of 10, enough for every signal.
            let x = { (n: Int) in (0..<n).map { Optional(50 + 10 * Double($0 % 5)) } }
            let thirteen = try last(signal, x(13) + [60]), fourteen = try last(signal, x(14) + [60])
            #expect(thirteen.comparison?.zScore == .unavailable([.insufficientBaseline]) && thirteen.maturity.tier == .l1)
            #expect(fourteen.comparison?.zScore.value != nil && fourteen.comparison?.percentile.value != nil && fourteen.maturity.tier == .l2)
            let sparse = try last(signal, x(80) + gaps(17) + x(13) + [60])
            #expect(sparse.comparison?.percentile == .unavailable([.sparseWindow]) && sparse.maturity.tier == .l4)

            let fiftyNine = try last(signal, x(59) + [60]), sixty = try last(signal, x(60) + [60])
            #expect(fiftyNine.lowMark == .unavailable([.insufficientBaseline]) && fiftyNine.maturity.tier == .l3)
            #expect(sixty.lowMark?.value != nil && sixty.maturity.tier == .l4)
        }
    }

    /// A long history can't make up for a thin last 90 days.
    @Test func maturityNeedsRecentValues() throws {
        let old = try last(.restingHeartRate, varied(300) + gaps(80) + varied(10) + [60])
        #expect(old.maturity == .init(tier: .l1, total: 310, recent: 10))
        #expect(old.lowMark == .unavailable([.sparseWindow]))
        // It doesn't depend on the day itself.
        #expect(try last(.restingHeartRate, varied(20) + [nil]).maturity == last(.restingHeartRate, varied(20) + [60]).maturity)
    }

    // MARK: Known answers

    @Test func hrvIsComparedAsALogarithm() throws {
        // e³ and e⁵ in turn: the median is e⁴, the spread 1.4826.
        let x: [Double?] = (0..<14).map { exp($0 % 2 == 0 ? 3 : 5) }
        let b = try last(.overnightHRV, x + [exp(5.4826)])
        #expect(abs(b.week.median.value! - exp(5)) < 1e-9, "Four of the last seven")
        #expect(abs(b.month.median.value! - exp(4)) < 1e-9, "Not the mean of both, which would be 84")
        #expect(abs(b.comparison!.zScore.value! - 1) < 1e-9 && b.comparison?.spread?.method == .mad)
        #expect(b.comparison?.percentile == .value(100))
    }

    @Test func percentileAndLowMark() throws {
        // Ties count as at or below: 12 of 15.
        let x: [Double?] = [1, 1, 1, 2, 2, 2, 3, 3, 3, 4, 4, 4, 5, 5, 5].map { 50 + $0 }
        #expect(try last(.restingHeartRate, x + [54]).comparison?.percentile == .value(80))
        // 1 to 61: the 5th percentile is the fourth value, by linear interpolation (type 7).
        let long: [Double?] = (1...61).map { 100 + Double($0) }
        let b = try last(.sleepDuration, long.reversed() + [130])
        #expect(b.lowMark == .value(104) && b.quarter.median == .value(131))
    }

    @Test func spreadThatIsTooSmall() throws {
        // All the same.
        let flat = try last(.restingHeartRate, .init(repeating: 60, count: 20) + [70])
        #expect(flat.comparison?.zScore == .unavailable([.lowDispersion]) && flat.comparison?.percentile.reasons == [.lowDispersion])
        #expect(flat.month.median == .value(60), "What is usual is still known")
        #expect(try last(.overnightHRV, .init(repeating: 60, count: 20) + [70]).comparison?.zScore.reasons == [.zeroDispersion])

        // Most are the same, so only the middle half shows any spread.
        let half: [Double?] = (0..<20).map { $0 < 11 ? 60 : 64 }
        let iqr = try last(.restingHeartRate, half + [62])
        #expect(iqr.comparison?.spread?.method == .iqr && abs(iqr.comparison!.zScore.value! - 2 * 1.349 / 4) < 1e-9)
        // A spread of about 3 is enough for the heart, but not for sleep.
        let small: [Double?] = (0..<20).map { 400 + Double($0 % 2) * 4 }
        #expect(try last(.sleepingHeartRate, small + [400]).comparison?.zScore.value != nil)
        #expect(try last(.sleepDuration, small + [400]).comparison?.zScore.reasons == [.lowDispersion])
        #expect(try last(.overnightHRV, half + [62]).comparison?.spread?.method == .iqr)
    }

    @Test func theSmallestSpreadItselfCounts() throws {
        let x = [0.0, 0, 1, 2, 2], edge = 1.4826
        #expect(RobustScale(x, minimum: edge)?.method == .mad)
        #expect(RobustScale(x, minimum: edge.nextUp) == nil, "The middle half is a little narrower here")
        let half = (0..<20).map { $0 < 11 ? 0.0 : 4 }, wide = 4 / 1.349
        #expect(RobustScale(half, minimum: wide)?.method == .iqr && RobustScale(half, minimum: wide)?.scale == wide)
        #expect(RobustScale(half, minimum: wide.nextUp) == nil)
        #expect(RobustScale([], minimum: 0) == nil)
    }

    @Test func regularityOnlyHasMedians() throws {
        let b = try last(.sleepRegularity, (0..<90).map { 20 + Double($0 % 7) * 5 } + [90])
        #expect(b.comparison == nil && b.lowMark == nil)
        #expect(b.week.median == .value(35) && b.month.median.value != nil && b.quarter.median.value != nil)
    }

    // MARK: What is missing or uncertain

    @Test func aMissingDayKeepsItsBaseline() throws {
        let b = try last(.restingHeartRate, varied(60) + [nil])
        #expect(b.month.median == .value(57) && b.lowMark?.value != nil && b.comparison?.spread != nil)
        #expect(b.comparison?.zScore == .unavailable([.noValue]) && b.observation.missing == .noSleep)
        // Both reasons, when both apply.
        #expect(try last(.restingHeartRate, varied(3) + [nil]).comparison?.zScore == .unavailable([.insufficientBaseline, .noValue]))
        #expect(try last(.restingHeartRate, varied(3) + [70]).observation.value == 70)
    }

    @Test func incompleteValues() throws {
        // 16 days, of which 3 are incomplete.
        func run(_ mode: DailyValues.Mode, target: Bool = false) throws -> Baseline {
            try last(.restingHeartRate, varied(16) + [60], mode: mode) { i, v in v.isIncomplete = i < 3 || (target && i == 16) }
        }
        let known = try run(.asKnown)
        #expect(known.month.used == 13 && known.month.incomplete == 3 && known.month.missing == 14)
        #expect(known.maturity.total == 13 && known.comparison?.zScore == .unavailable([.insufficientBaseline]))
        let rebuilt = try run(.rebuilt)
        #expect(rebuilt.month.used == 16 && rebuilt.month.incomplete == 3 && rebuilt.comparison?.zScore.value != nil)
        // The day itself.
        let day = try last(.restingHeartRate, varied(20) + [60], mode: .asKnown) { i, v in v.isIncomplete = i == 20 }
        #expect(day.comparison?.zScore == .unavailable([.incompleteReplay]) && day.month.median.value != nil && day.observation.value == 60)
        let now = try run(.rebuilt, target: true)
        #expect(now.comparison?.zScore.value != nil && now.observation.isIncomplete)
    }

    @Test func whereTheValuesComeFrom() throws {
        let b = try last(.restingHeartRate, varied(40) + [60]) { i, v in
            if (15..<20).contains(i) { v.watch.inUse = oldWatch.key; v.sources = [oldWatch.key] }
            if i >= 35 { v.timeZoneId = "Europe/Berlin" }
            if i == 30 { v.isTimeZoneCertain = false; v.watch.isAmbiguous = true }
        }
        #expect(b.month.watches == [watch.key, oldWatch.key, watch.key] && b.week.watches == [watch.key])
        #expect(b.month.sources == [oldWatch.key, watch.key].sorted() && b.month.timeZones == ["UTC", "Europe/Berlin"])
        #expect(b.month.uncertainTimeZones == 1 && b.month.ambiguousWatches == 1 && b.week.uncertainTimeZones == 0)
        #expect(b.week.days == first.advanced(by: 33)...first.advanced(by: 39))
        #expect(b.quarter.days == first.advanced(by: -50)...first.advanced(by: 39))
    }

    // MARK: No later data

    /// Cut the days off after each one. What was calculated for it must stay the same.
    @Test func laterDaysChangeNothing() throws {
        // Written out in steps: Xcode 27.3 took too long to work out the types in one line.
        let x: [Double?] = (0..<150).map { (i: Int) -> Double? in
            let value = 50 + (i * 7) % 13 + (i > 100 ? 20 : 0)
            return i % 11 == 0 ? nil : Double(value)
        }
        for signal in Signal.allCases {
            let days = first...first.advanced(by: 149), all = Baselines(daily(signal, x), days, .init())
            #expect(all.values.count == 150 * 5)
            for i in 0..<150 {
                #expect(try last(signal, Array(x[...i])) == all[signal, first.advanced(by: i)], "\(signal), day \(i)")
            }
            // The day itself never counts towards its own baseline.
            var other = x
            other[120] = 500
            let changed = try #require(Baselines(daily(signal, other), days, .init())[signal, first.advanced(by: 120)])
            let same = try #require(all[signal, first.advanced(by: 120)])
            #expect(changed.month == same.month && changed.quarter == same.quarter && changed.maturity == same.maturity && changed.lowMark == same.lowMark)
        }
    }

    // MARK: From the record

    private func history(days: Int, delay: (Int) -> TimeInterval = { _ in 300 }) -> RecordHistory {
        let start = at("2025-06-01 00:00"), snapshot = SyntheticData.snapshot(days: days, endingAt: at("2026-01-01 00:00").addingTimeInterval(Double(days) * 86_400))
        let used = Set(Signal.allCases.flatMap(\.inputs))
        return RecordHistory(info: RecordInfo(startedAt: start), entries: snapshot.records.filter { used.contains($0.metric) }.enumerated().map {
            .init(record: $1, firstObservedAt: $1.end.addingTimeInterval(delay($0)))
        }, settings: [.init(name: .timeZone, value: "UTC", date: start), .init(name: .firstImport, value: "done", date: start)])
    }

    @Test func fromTheRecord() throws {
        let h = history(days: 100), days = first.advanced(by: 60)...first.advanced(by: 99)
        let all = try Baselines.rebuilt(h, days: days, now: end)
        let latest = try #require(all[.sleepingHeartRate, days.upperBound])
        #expect(latest.maturity.tier == .l4 && latest.comparison?.zScore.value != nil && latest.month.watches.count == 1)
        #expect(all.daily.mode == .rebuilt && all.daily.asOf == end && all[.sleepDuration, first] == nil)
        // The days asked for don't change the answer, and neither does the order of the readings.
        var other = h
        other.entries.shuffle()
        let one = try Baselines.rebuilt(other, days: days.upperBound...days.upperBound, now: end)
        #expect(one.values == all.values.filter { $0.day == days.upperBound })
        #expect(one[.sleepingHeartRate, days.upperBound]?.maturity.total == latest.maturity.total)
    }

    @Test func lateAndDeletedReadings() throws {
        // Every tenth reading arrives two weeks late.
        let h = history(days: 60) { $0 % 10 == 0 ? 14 * 86_400 : 300 }
        let day = first.advanced(by: 45), noon = at("2026-01-01 12:00").addingTimeInterval(45 * 86_400)
        var short = h
        short.entries.removeAll { $0.firstObservedAt > noon }
        let known = try Baselines.asKnown(h, days: day...day, at: noon)
        #expect(try Baselines.asKnown(short, days: day...day, at: noon) == known)
        // A deletion afterwards takes that day out of what was known, and leaves the others.
        var gone = h
        gone.tombstones = [.init(metric: .restingHeartRate, day: first.advanced(by: 30), firstObservedAt: noon.addingTimeInterval(-10 * 86_400),
                                 deletedAt: noon.addingTimeInterval(86_400))]
        let before = try #require(known[.restingHeartRate, day]), after = try #require(try Baselines.asKnown(gone, days: day...day, at: noon)[.restingHeartRate, day])
        let hadValue = known.daily[.restingHeartRate, first.advanced(by: 30)]?.value != nil
        #expect(after.month.used == before.month.used - (hadValue ? 1 : 0) && after.month.incomplete == (hadValue ? 1 : 0))
        #expect(try Baselines.asKnown(gone, days: day...day, at: noon)[.sleepDuration, day] == known[.sleepDuration, day])
    }

    @Test func aYearIsQuick() throws {
        let h = history(days: 365), days = first...first.advanced(by: 364), clock = ContinuousClock()
        var daily: DailyValues?, result: Baselines?
        let values = try clock.measure { daily = try .rebuilt(h, days: first.advanced(by: -91)...days.upperBound, now: end) }
        let took = try clock.measure { result = Baselines(try #require(daily), days, .init()) }
        print("MEASURED a year of values in \(values), baselines from them in \(took)")
        #expect(result?.values.count == 365 * 5)
        #expect(result?.values == (try Baselines.rebuilt(h, days: days, now: end).values))
    }
}
