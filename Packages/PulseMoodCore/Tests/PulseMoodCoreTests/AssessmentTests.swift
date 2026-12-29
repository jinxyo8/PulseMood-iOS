import Foundation
@testable import PulseMoodCore
import Testing

@Suite struct AssessmentTests {
    private let first = LocalDay(at("2026-01-01 00:00"), in: utc)
    private let end = at("2030-01-01 00:00")
    private typealias Change = (Int, inout DailyValue) -> Void

    /// 40 good days unless said otherwise, for the signal and for sleep. Day 0 is the one looked at, day -1 the one before.
    private func assess(_ signal: Signal, before: Int = 40, mode: DailyValues.Mode = .rebuilt,
                        _ change: Change = { _, _ in }, value: ((Int) -> Double)? = nil) -> Assessments.Day {
        func spread(_ i: Int) -> Double {
            if let value { return value(i) }
            return Double(60 + (i + 400) % 5 * 10)
        }
        var values: [DailyValue] = []
        for i in -140...0 {
            for s in Signal.allCases {
                let hasValue = i >= -before && (s == signal || s == .sleepDuration)
                var v = DailyValue(signal: s, day: first.advanced(by: i), value: nil, missing: .noSleep, isIncomplete: false, used: 14,
                                   excluded: 0, sources: [watch.key], watch: .init(chosen: nil, inUse: watch.key), timeZoneId: "UTC",
                                   isTimeZoneCertain: true, utcOffset: 0)
                if hasValue { v.value = spread(i); v.missing = nil }
                if s != .restingHeartRate, s != .sleepRegularity { v.hasSleepStages = true }
                if s == .sleepingHeartRate { v.used = 60; v.coveredQuarters = 4 }
                if s == signal || (signal == .sleepRegularity && s == .sleepDuration) { change(i, &v) }
                values.append(v)
            }
        }
        let baselines = Baselines(DailyValues(mode, asOf: end, values: values), first...first, .init())
        return Assessments(baselines)[signal, first]!
    }
    private func quality(_ signal: Signal, _ change: @escaping (inout DailyValue) -> Void) -> Assessment {
        assess(signal) { i, v in if i == 0, v.signal == signal { change(&v) } }.quality
    }
    private func weak(_ a: Assessment) -> [AssessmentReason.Weakness] {
        a.findings.compactMap { if case .weakness(let w) = $0.reason { w } else { nil } }
    }

    @Test func goodDaysAreHigh() {
        for signal in Signal.allCases {
            let a = assess(signal)
            #expect(a.quality.level == .high && a.quality.findings.isEmpty, "\(signal)")
            #expect(a.confidence.level == .high && a.confidence.findings.isEmpty, "\(signal)")
            #expect(a.quality.parameterVersion == "0.2.0-provisional" && a.confidence.parameterVersion == a.quality.parameterVersion)
        }
    }

    // MARK: Data quality

    @Test func howManyReadings() {
        for (count, level) in [(1, ConfidenceTier.low), (2, .low), (3, .medium), (4, .medium), (5, .high)] {
            let a = quality(.overnightHRV) { $0.used = count }
            #expect(a.level == level && weak(a) == (level == .high ? [] : [.fewHRVReadings]))
        }
        for (count, level) in [(9, ConfidenceTier.low), (10, .medium), (29, .medium), (30, .high)] {
            let a = quality(.sleepingHeartRate) { $0.used = count }
            #expect(a.level == level && weak(a) == (level == .high ? [] : [.fewSleepingHeartRateReadings]))
        }
        for (count, level) in [(1, ConfidenceTier.low), (2, .medium), (3, .high), (4, .high)] {
            let a = quality(.sleepingHeartRate) { $0.coveredQuarters = count }
            #expect(a.level == level && weak(a) == (level == .high ? [] : [.limitedSleepingHeartRateCoverage]))
        }
        for (count, level) in [(10, ConfidenceTier.medium), (12, .medium), (13, .high), (14, .high)] {
            let a = quality(.sleepRegularity) { $0.used = count }
            #expect(a.level == level && weak(a) == (level == .high ? [] : [.limitedRegularNights]))
        }
        #expect(quality(.overnightHRV) { $0.used = 6; $0.excluded = 6 }.level == .high)
        #expect(weak(quality(.overnightHRV) { $0.used = 6; $0.excluded = 7 }) == [.manyHRVExclusions])
        // Other signals have no such limits.
        #expect(quality(.restingHeartRate) { $0.used = 1; $0.excluded = 3 }.level == .high)
    }

    @Test func stagesWatchAndZone() {
        for signal in [Signal.overnightHRV, .sleepDuration] {
            #expect(weak(quality(signal) { $0.hasSleepStages = false }) == [.noSleepStages])
        }
        for signal in [Signal.overnightHRV, .sleepingHeartRate, .restingHeartRate, .sleepDuration] {
            #expect(weak(quality(signal) { $0.watch.chosen = oldWatch.key }) == [.watchFallback])
            #expect(weak(quality(signal) { $0.watch.isAmbiguous = true }) == [.watchAmbiguous])
            // Being picked isn't enough: the readings came from the phone.
            #expect(weak(quality(signal) { $0.sources = [phone.key] }) == [.sourceUncertain])
            #expect(weak(quality(signal) { $0.watch.inUse = nil }) == [.sourceUncertain])
            #expect(weak(quality(signal) { $0.isTimeZoneCertain = false }) == [.timeZoneUncertain])
            #expect(quality(signal) { $0.isTimeZoneCertain = false }.level == .medium)
        }
    }

    @Test func noValueIsUnknown() {
        let a = quality(.sleepingHeartRate) { $0.value = nil; $0.missing = .noSleepStages; $0.used = 0 }
        #expect(a.level == .unknown && a.findings.map(\.reason.code) == ["no_sleep_stages"])
        let gone = quality(.restingHeartRate) { $0.value = nil; $0.missing = .noRestingHeartRate; $0.isIncomplete = true }
        #expect(gone.level == .unknown && gone.findings.map(\.reason.code) == ["no_resting_heart_rate", "incomplete_replay"])
        #expect(quality(.restingHeartRate) { $0.isIncomplete = true }.level == .low)
    }

    @Test func everyReasonIsKeptInOrder() {
        let a = quality(.sleepingHeartRate) { $0.used = 20; $0.coveredQuarters = 1; $0.isTimeZoneCertain = false; $0.watch.chosen = oldWatch.key }
        #expect(a.level == .low)
        #expect(weak(a) == [.limitedSleepingHeartRateCoverage, .fewSleepingHeartRateReadings, .watchFallback, .timeZoneUncertain])
        #expect(a.findings.map(\.level) == [.low, .medium, .medium, .medium])
        #expect(Set(AssessmentReason.Weakness.allCases.map(\.rawValue)).count == AssessmentReason.Weakness.allCases.count)
    }

    /// The nights count together. The day itself may have none.
    @Test func regularityLooksAtItsNights() {
        func run(_ nights: ClosedRange<Int>, _ change: @escaping (inout DailyValue) -> Void) -> [AssessmentReason.Weakness] {
            weak(assess(.sleepRegularity) { i, v in if v.signal == .sleepDuration, nights.contains(i) { change(&v) } }.quality)
        }
        // A third of 14 is between 4 and 5.
        #expect(run(-3...0) { $0.hasSleepStages = false } == [] && run(-4...0) { $0.hasSleepStages = false } == [.noSleepStages])
        #expect(run(-4...0) { $0.sources = [phone.key] } == [.sourceUncertain] && run(-4...0) { $0.watch.chosen = "x" } == [.watchFallback])
        #expect(run(-20 ... -14) { $0.sources = [phone.key] } == [], "Older nights")
        #expect(run(0...0) { $0.value = nil; $0.watch.inUse = nil; $0.sources = [] } == [])
    }

    // MARK: Confidence

    @Test func howManyValuesBefore() {
        let unavailable = assess(.restingHeartRate, before: 13).confidence
        #expect(unavailable.level == .unknown && unavailable.findings.map(\.reason) == [.unavailable(.insufficientBaseline)])
        #expect(weak(assess(.restingHeartRate, before: 14).confidence) == [.earlyBaseline, .limitedReference])
        #expect(weak(assess(.restingHeartRate, before: 20).confidence) == [.earlyBaseline, .limitedReference])
        #expect(weak(assess(.restingHeartRate, before: 21).confidence) == [.earlyBaseline])
        #expect(weak(assess(.restingHeartRate, before: 29).confidence) == [.earlyBaseline])
        #expect(assess(.restingHeartRate, before: 30).confidence.level == .high)
        // Old enough, but thin lately.
        let thin = assess(.restingHeartRate, before: 100) { i, v in if (-10 ... -1).contains(i) { v.value = nil } }.confidence
        #expect(thin.level == .medium && weak(thin) == [.limitedReference])
        // Hardly any spread in the values around the middle.
        let iqr = assess(.restingHeartRate, value: { $0 % 9 < -4 ? 70 : 60 }).confidence
        #expect(weak(iqr) == [.iqrFallback])
    }

    /// Good value, weak history, and the other way round.
    @Test func theTwoAreIndependent() {
        let change = assess(.overnightHRV) { i, v in if i < 0 { v.watch.inUse = oldWatch.key; v.sources = [oldWatch.key] } }
        #expect(change.quality.level == .high && change.confidence.level == .low && weak(change.confidence) == [.deviceChange])
        let few = assess(.overnightHRV) { i, v in if i == 0 { v.used = 1 } }
        #expect(few.quality.level == .low && few.confidence.level == .high)
    }

    @Test func aChangeOfWatch() {
        /// The last days before this one, and this one, are from the new watch.
        func run(_ days: Int, _ signal: Signal = .restingHeartRate, source: SampleSource = watch) -> Assessment {
            assess(signal) { i, v in if i < -days { v.watch.inUse = oldWatch.key; v.sources = [oldWatch.key] } else { v.sources = [source.key] } }.confidence
        }
        #expect(run(13).level == .low && weak(run(13)) == [.deviceChange])
        #expect(run(14).level == .medium && weak(run(14)) == [.deviceChange])
        #expect(run(30).level == .high)
        // The new one was picked, but the phone made the readings.
        #expect(weak(run(14, source: phone)) == [.sourceUncertain])
        // Never any watch: not sure, but no change either.
        let none = assess(.restingHeartRate) { _, v in v.watch.inUse = nil; v.sources = [phone.key] }.confidence
        #expect(none.level == .medium && weak(none) == [.sourceUncertain])
        // Fewer than 14 from this watch, but no other one.
        let gaps = assess(.restingHeartRate) { i, v in if i < 0, i % 4 == 0 { v.sources = [phone.key] } }.confidence
        #expect(gaps.level == .high)
        // The nights behind regularity: 43 of them. The newest one takes the place of the day.
        #expect(weak(run(13, .sleepRegularity)) == [.deviceChange] && run(13, .sleepRegularity).level == .low)
        #expect(run(14, .sleepRegularity).level == .medium)
    }

    /// Only nights that a regularity value of the last 30 days was made of, and the newest one as it is.
    @Test func theNightsBehindRegularity() {
        func run(_ source: @escaping (Int) -> SampleSource?, values: ClosedRange<Int> = -30 ... -1) -> Assessment {
            assess(.sleepRegularity, before: 60) { i, v in
                if v.signal == .sleepRegularity { if !values.contains(i) { v.value = nil; v.missing = .sparseWindow } }
                else if let s = source(i) { v.sources = [s.key]; v.watch.inUse = s.isAppleWatchHardware ? s.key : watch.key }
                else { v.value = nil; v.missing = .noSleep; v.sources = [] }
            }.confidence
        }
        // 12 nights from the new watch, and the last one from the phone: not sure which watch it is now.
        let phoneLast = run { $0 == -1 ? phone : $0 >= -13 ? watch : oldWatch }
        #expect(phoneLast.level == .medium && weak(phoneLast) == [.deviceChange, .sourceUncertain])
        #expect(run { $0 >= -13 ? watch : oldWatch }.level == .low)
        // Day -43 only belongs to the value of day -30. Without that value, its watch says nothing.
        let old = { (i: Int) -> SampleSource? in i == -43 ? oldWatch : i < -30 && i > -43 ? nil : watch }
        #expect(weak(run(old)) == [.deviceChange])
        #expect(weak(run(old, values: -29 ... -1)) == [.earlyBaseline], "29 values, and no other watch")
        #expect(run { _ in watch }.level == .high)
    }

    @Test func timeZones() {
        func run(_ offsets: [Int: Int], missing: Set<Int> = [], _ signal: Signal = .sleepDuration) -> [AssessmentReason.Weakness] {
            var now = 0
            let all = (-140...0).reduce(into: [Int: Int]()) { now = offsets[$1] ?? now; $0[$1] = now }
            return weak(assess(signal) { i, v in v.utcOffset = all[i]; if missing.contains(i) { v.value = nil } }.confidence)
        }
        #expect(run([-10: 3600]) == [] && run([-10: 7199]) == [])
        #expect(run([-10: 7200]) == [.timeZoneChange] && run([-10: -7200]) == [.timeZoneChange])
        #expect(run([0: 7200]) == [.timeZoneChange], "The step to the day itself")
        #expect(run([-10: 7200], missing: [-12, -11, -10, -9]) == [.timeZoneChange], "Missing days don't hide it")
        #expect(run([-31: 7200]) == [], "Before the window")
        #expect(run([-20: 3600, -5: 7200]) == [], "Two small steps")
        #expect(run([0: 7200], .sleepRegularity) == [], "Only the median")
        // An uncertain zone has no offset to compare, and is another reason.
        func uncertain(_ days: ClosedRange<Int>) -> [AssessmentReason.Weakness] {
            weak(assess(.sleepDuration) { i, v in if days.contains(i) { v.utcOffset = nil; v.isTimeZoneCertain = false } }.confidence)
        }
        #expect(uncertain(-9 ... -1) == [] && uncertain(-10 ... -1) == [.timeZoneUncertain])
        #expect(weak(assess(.sleepDuration) { i, v in v.watch.isAmbiguous = (-10 ... -1).contains(i) }.confidence) == [.watchAmbiguous])
    }

    @Test func incompleteHistory() {
        func run(_ mode: DailyValues.Mode, _ days: Int, isGone: Bool = false) -> Assessment {
            assess(.restingHeartRate, mode: mode) { i, v in
                if i < 0, i >= -days { v.isIncomplete = true; if isGone { v.value = nil; v.missing = .noRestingHeartRate } }
            }.confidence
        }
        for mode in [DailyValues.Mode.rebuilt, .asKnown] {
            #expect(run(mode, 0).level == .high)
            #expect(run(mode, 1).level == .medium && weak(run(mode, 1)) == [.incompleteReference])
            #expect(run(mode, 9).level == .medium && run(mode, 10).level == .low && run(mode, 11).level == .low)
            // The same when nothing is left of the value.
            #expect(run(mode, 9, isGone: true).level == .medium && run(mode, 10, isGone: true).level == .low)
        }
        // As known then, they aren't used, so there are fewer left.
        #expect(weak(run(.asKnown, 10)) == [.incompleteReference, .limitedReference] && weak(run(.rebuilt, 10)) == [.incompleteReference])
    }

    @Test func regularityWithoutADay() {
        let a = assess(.sleepRegularity) { i, v in if i == 0 { v.value = nil; v.missing = .sparseWindow } }
        #expect(a.quality.level == .unknown && a.confidence.level == .high)
        // The values hardly differ, which only matters for a comparison.
        #expect(assess(.sleepRegularity, value: { _ in 30 }).confidence.level == .high)
        #expect(assess(.sleepDuration, value: { _ in 30 }).confidence.findings.map(\.reason.code) == ["low_dispersion"])
    }

    // MARK: From the record

    @Test func quartersOfTheNight() {
        // Two hours, a gap, and two more: a quarter is one hour of sleep.
        let start = at("2026-01-02 00:00"), hour = 3600.0
        let set = IntervalSet([.init(start, start + 2 * hour), .init(start + 5 * hour, start + 7 * hour)])
        func quarters(_ hours: [Double]) -> Int { DailyCalculation.quarters(of: set, with: hours.map { start + $0 * hour }) }
        #expect(quarters([]) == 0 && quarters([0, 0.5, 0.99]) == 1 && quarters([0.5, 1]) == 2)
        #expect(quarters([1.5, 5.5, 6]) == 3 && quarters([0, 1, 5, 7]) == 4)
    }

    private func night(_ days: ClosedRange<Int>, readings hours: ClosedRange<Double>, stage: SleepStage = .core, zone: String = "UTC") -> [HealthRecord] {
        days.flatMap { day -> [HealthRecord] in
            let midnight = at("2026-01-01 00:00") + Double(day) * 86_400
            return [HealthRecord(PulseMoodCoreTests.night(midnight, midnight + 8 * 3600, stage: stage, zone: zone))]
                + stride(from: hours.lowerBound, to: hours.upperBound, by: 0.05).map {
                    HealthRecord(q(.heartRate, 55 + Double(day % 5), midnight + $0 * 3600, nil, watch))
                }
        }
    }
    private func assess(_ records: [HealthRecord], on day: Int, marks: [SampleLedger.Tombstone] = [], at time: Date? = nil) throws -> Assessments {
        let start = at("2025-06-01 00:00"), d = first.advanced(by: day)
        let h = RecordHistory(info: RecordInfo(startedAt: start), entries: records.map { .init(record: $0, firstObservedAt: $0.end) }, tombstones: marks,
                              settings: [.init(name: .timeZone, value: "UTC", date: start), .init(name: .firstImport, value: "done", date: start)])
        return Assessments(try time.map { try .asKnown(h, days: d...d, at: $0) } ?? .rebuilt(h, days: d...d, now: end))
    }

    @Test func fromTheRecord() throws {
        let day = first.advanced(by: 41), history = night(1...40, readings: 0...8)
        let good = try #require(try assess(history + night(41...41, readings: 0...8), on: 41)[.sleepingHeartRate, day])
        #expect(good.quality.level == .high && good.confidence.level == .high)
        // 36 readings, but all of them in the first quarter.
        let early = try #require(try assess(history + night(41...41, readings: 0...1.8), on: 41)[.sleepingHeartRate, day])
        #expect(early.quality.level == .low && weak(early.quality) == [.limitedSleepingHeartRateCoverage] && early.confidence.level == .high)
        let plain = try assess(history + night(41...41, readings: 0...8, stage: .unspecified), on: 41)
        #expect(plain[.sleepingHeartRate, day]?.quality.findings.map(\.reason.code) == ["no_sleep_stages"])
        #expect(weak(plain[.sleepDuration, day]!.quality) == [.noSleepStages] && plain[.sleepDuration, day]?.quality.level == .medium)
        // Five hours east: the step is seen, and one of a single hour isn't.
        #expect(weak(try assess(history + night(41...41, readings: 0...8, zone: "Asia/Karachi"), on: 41)[.sleepingHeartRate, day]!.confidence) == [.timeZoneChange])
        #expect(try assess(history + night(41...41, readings: 0...8, zone: "Europe/Berlin"), on: 41)[.sleepingHeartRate, day]?.confidence.level == .high)
    }

    /// What was known then doesn't change with later readings, but says so when something was deleted since.
    @Test func lookingBack() throws {
        let day = first.advanced(by: 40), noon = at("2026-01-01 12:00") + 40 * 86_400
        let records = night(1...60, readings: 0...8)
        let known = try assess(records, on: 40, at: noon)
        #expect(try assess(records.filter { $0.end <= noon }, on: 40, at: noon) == known)
        #expect(known[.sleepingHeartRate, day]?.confidence.level == .high)
        let marks = (20...30).map {
            SampleLedger.Tombstone(metric: .heartRate, day: first.advanced(by: $0), firstObservedAt: noon - 86_400 * 9, deletedAt: noon + 86_400)
        }
        let later = try #require(try assess(records, on: 40, marks: marks, at: noon)[.sleepingHeartRate, day])
        #expect(later.confidence.level == .low && weak(later.confidence).first == .incompleteReference && later.quality.level == .high)
    }
}
