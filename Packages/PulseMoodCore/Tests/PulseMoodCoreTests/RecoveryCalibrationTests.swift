import Foundation
@testable import PulseMoodCore
import Testing

@Suite struct RecoveryCalibrationTests {
    private typealias State = OvernightRecovery.State

    /// 60 usual nights, then these, one a day. Numbers are spreads, nil is a night without the watch.
    private func calibration(_ nights: [(hrv: Double, heart: Double, sleep: Double)?], last: Int? = nil,
                             change: (inout [MadeUpNight]) -> Void = { _ in }) -> RecoveryCalibration {
        func night(_ x: (hrv: Double, heart: Double, sleep: Double)) -> MadeUpNight {
            .init((hrv: exp(4 + x.hrv / 10 * 1.4826), heartRate: 60 + 2 * x.heart * 1.4826, sleep: 420 + 20 * x.sleep * 1.4826))
        }
        // Evenly between -1.35 and 1.35, so one more night hardly moves the median. Their spread is 1.
        let usual = (0..<60).map { i in
            let x = (Double(i * 7 % 30) + 0.5) / 30 * 2.698 - 1.349
            return night((x, x, x))
        }
        var all = usual + nights.map { x in
            var out = night(x ?? (0, 0, 0))
            if x == nil { out.values = nil }
            return out
        }
        change(&all)
        let end = all.count - 1
        return RecoveryCalibration(.madeUp(all, days: 30...end), days: LocalDay(number: end + 1 - (last ?? nights.count))...LocalDay(number: end))
    }
    private func at(_ limit: Double, _ c: RecoveryCalibration) throws -> RecoveryCalibration.Count { try #require(c.counts.first { $0.limit == limit }) }

    private let less = (hrv: -3.0, heart: 3.0, sleep: 0.0), more = (hrv: 3.0, heart: -3.0, sleep: 0.0), usual = (hrv: 0.0, heart: 0.0, sleep: 0.0)

    /// A night without a result is never bridged.
    @Test func gapsEndRunsAndPairs() throws {
        let gap = try at(1, calibration([less, nil, less]))
        #expect(gap.nights == [.less: 2, .notEnoughData: 1] && gap.longest[.less] == 1 && gap.changed == 0)
        #expect(calibration([less, nil, less]).pairs == 0)

        let across = calibration([more, nil, less])
        #expect(across.pairs == 0)
        #expect(try at(1, across).changed == 0 && at(1, across).moreToLess == 0)

        let row = calibration([more, less, less])
        #expect(row.pairs == 2)
        let count = try at(1, row)
        #expect(count.changed == 1 && count.moreToLess == 1 && count.lessToMore == 0 && count.longest == [.more: 1, .less: 2])
        #expect(try at(1, calibration([less, more])).lessToMore == 1)
    }

    @Test func bothDenominators() {
        let c = calibration([usual, nil, less, usual, nil]) { all in all[63].isThin = true }
        #expect(c.total == 5 && c.recorded == 3 && c.judged == 2)
        #expect(c.causes == [.noSleep: 2, .quality: 1])
        #expect(c.lessCertain == 0 && c.withoutSleepDuration == 0)
    }

    /// The oldest night of the year counts too, here as the 60th with a result.
    @Test func theWholeYear() {
        func calibration(oldest isThere: Bool) -> RecoveryCalibration {
            var nights = (0..<400).map { i in
                let x = (Double(i * 7 % 30) + 0.5) / 30 * 2.7 - 1.35
                return MadeUpNight((hrv: exp(4 + x / 10), heartRate: 60 + 2 * x, sleep: 420 + 20 * x))
            }
            // Today is day 399, so the year begins with day 34. 59 more nights follow it.
            for i in 94..<400 { nights[i].values = nil }
            if !isThere { nights[34].values = nil }
            return RecoveryCalibration(Trends(.madeUp(nights, days: 33...399), [], today: LocalDay(number: 399)), last: 365)
        }
        let with = calibration(oldest: true), without = calibration(oldest: false)
        #expect(with.total == 365 && with.days.lowerBound.number == 34)
        #expect(with.judged == 60 && with.evidence == .usable && without.judged == 59 && without.evidence == .exploratory)
    }

    @Test func whyThereIsNoResult() {
        // Two weeks with another watch: it needs 14 nights of its own.
        let watch = calibration(Array(repeating: usual, count: 5)) { all in for i in 60..<65 { all[i].watch = "new" } }
        #expect(watch.judged == 0 && watch.causes == [.watchChange: 5])
        let short = calibration([usual]) { all in for i in 30..<55 { all[i].values = nil } }
        #expect(short.judged == 0 && short.causes == [.shortHistory: 1])
    }

    @Test func whichSignalItWas() throws {
        let c = try at(1, calibration([(-3, 0, 0), (0, 3, 0), (0, 0, -3), (0, 0, 3), (3, 0, 0)]))
        #expect(c.single == [.overnightHRV: 2, .sleepingHeartRate: 1, .sleepDuration: 1])
        #expect(c.nights == [.oneSignal: 4, .usual: 1])
    }

    /// The same nights for every limit, and what a calmer one hides.
    @Test func otherLimits() throws {
        let c = calibration([(-1.35, 1.35, 0), (-1.1, 1.35, 0), (-1.1, 0, 0), (-3, 3, 0)])
        #expect(c.counts.map(\.limit) == [0.67, 1, 1.25, 1.5])
        #expect(c.counts.allSatisfy { $0.nights.values.reduce(0, +) == 4 })
        #expect(try at(1, c).nights == [.less: 3, .oneSignal: 1])
        #expect(try at(1.25, c).nights == [.less: 2, .oneSignal: 1, .usual: 1])
        #expect(try at(1.5, c).nights == [.less: 1, .usual: 3])
        #expect(c.moves(from: 1, to: 1.5) == [.init(from: .less, to: .usual, nights: 2), .init(from: .oneSignal, to: .usual, nights: 1)])
        #expect(c.moves(from: 1, to: 1.25) == [.init(from: .less, to: .oneSignal, nights: 1), .init(from: .oneSignal, to: .usual, nights: 1)])
        #expect(c.moves(from: 1.5, to: 1) == [.init(from: .usual, to: .less, nights: 2), .init(from: .usual, to: .oneSignal, nights: 1)])
        #expect(c.moves(from: 1, to: 1).isEmpty)
    }

    /// The made-up year: a shorter period is only a part of the longer one, and today isn't counted.
    @Test func periodsDontChangeResults() throws {
        let now = PulseMoodCoreTests.at("2026-06-01 12:00")
        let trends = try Trends.rebuilt(SyntheticData.history(on: now, zone: utc), now: now, zone: utc)
        let year = RecoveryCalibration(trends, last: 365), month = RecoveryCalibration(trends, last: 30)
        #expect(month.days.upperBound == trends.today.advanced(by: -1) && month.total == 30)
        #expect(year.total == 365 && year.days.lowerBound == trends.today.advanced(by: -365) && year.pairs <= 364)
        for (n, count) in month.counts.enumerated() {
            var expected: [OvernightRecovery.State: Int] = [:], p = RecoveryParameters()
            p.limit = count.limit
            for back in 1...30 { expected[try #require(OvernightRecovery(trends.assessments, trends.today.advanced(by: -back), parameters: p)).state, default: 0] += 1 }
            #expect(count.nights == expected && count.nights.allSatisfy { year.counts[n].nights[$0]! >= $1 })
        }
        #expect(year.judged > 200 && year.recorded >= year.judged && year.recorded < year.total)
        #expect(year.counts.allSatisfy { $0.nights[.notEnoughData] == year.total - year.judged && $0.changed <= year.pairs })
    }

    @Test func words() {
        for language in ReportLanguage.allCases {
            let w = RecoveryTexts(language)
            let all = OvernightRecovery.State.allCases.map(w.title) + RecoveryCalibration.Cause.allCases.map(w.cause)
                + [.tooLittle, .exploratory, .usable, .good].map(w.evidence)
            #expect(Set(all).count == all.count && !all.contains(""))
            #expect(all.allSatisfy { ($0.range(of: "\\p{Han}", options: .regularExpression) != nil) == (language == .chinese) })
        }
        let w = RecoveryTexts(.english)
        #expect(RecoveryCalibration.limits.map(w.limit) == ["0.67", "1.0", "1.25", "1.5"])
        #expect(w.share(1, of: 3) == "1 (33%)" && w.share(0, of: 0) == "0" && w.percent(1, of: 0) == "–")
        #expect(w.nights(1) == "1 night" && w.nights(2) == "2 nights")
    }
}
