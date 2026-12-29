import Foundation
@testable import PulseMoodCore
import Testing

/// Made-up nights in UTC unless a test says otherwise. Everything counts as seen when it ended.
@Suite struct DailyValuesTests {
    private let first = LocalDay(at("2026-01-01 00:00"), in: utc)
    /// Later than everything here.
    private let end = at("2027-01-01 00:00")

    // MARK: Building a record

    /// Midnight of a day counted from the first, plus hours.
    private func time(_ day: Int, _ hour: Double) -> Date { at("2026-01-01 00:00").addingTimeInterval(Double(day) * 86_400 + hour * 3600) }
    private func entry(_ r: HealthRecord, seen: Date? = nil) -> SampleLedger.Entry { .init(record: r, firstObservedAt: seen ?? r.end) }
    private func reading(_ m: MetricType, _ v: Double, _ t: Date, _ source: SampleSource = watch, to: Date? = nil) -> HealthRecord {
        HealthRecord(q(m, v, t, to, source))
    }
    private func sleep(_ from: Date, _ to: Date, _ stage: SleepStage = .core, _ source: SampleSource = watch,
                       zone: String? = nil) -> HealthRecord {
        HealthRecord(night(from, to, stage: stage, zone: zone, source: source))
    }
    /// 23:00 to 07:00 with heart rate and the given HRV readings, an hour apart from midnight on.
    private func fullNight(_ day: Int, hrv: [Double] = [50], heartRate: Double = 55, _ source: SampleSource = watch) -> [HealthRecord] {
        [sleep(time(day, -1), time(day, 7), .core, source)]
            + stride(from: -0.9, to: 6.9, by: 0.2).map { reading(.heartRate, heartRate, time(day, $0), source) }
            + hrv.enumerated().map { reading(.hrvSDNN, $1, time(day, Double($0) * 0.5 + 0.05), source) }
    }
    private func history(_ entries: [SampleLedger.Entry], marks: [SampleLedger.Tombstone] = [], states: [RecordState] = [],
                         settings: [SettingChange] = []) -> RecordHistory {
        let start = time(-400, 0)
        return RecordHistory(info: RecordInfo(startedAt: start), entries: entries, tombstones: marks,
                             states: Dictionary(uniqueKeysWithValues: states.map { ($0.metric, $0) }),
                             settings: [.init(name: .timeZone, value: "UTC", date: start),
                                        .init(name: .firstImport, value: "done", date: start)] + settings)
    }
    private func value(_ signal: Signal, _ day: Int, _ records: [HealthRecord], states: [RecordState] = [],
                       settings: [SettingChange] = []) throws -> DailyValue {
        let d = first.advanced(by: day)
        let all = try DailyValues.rebuilt(history(records.map { entry($0) }, states: states, settings: settings), days: d...d, now: end)
        return try #require(all[signal, d])
    }

    // MARK: Known answers

    @Test func eachSignalHasItsValue() throws {
        var records = fullNight(1, hrv: [40, 44, 60], heartRate: 52)
        records += [sleep(time(1, 7), time(1, 7.5), .awake), sleep(time(1, 7.5), time(1, 8), .rem),
                    reading(.heartRate, 90, time(1, 7.2)), reading(.restingHeartRate, 58, time(1, 0.1), to: time(1, 23)),
                    // A nap isn't part of the night.
                    sleep(time(1, 13), time(1, 14))]
        let hrv = try value(.overnightHRV, 1, records)
        #expect(hrv.value == 44 && hrv.used == 3 && hrv.excluded == 0 && hrv.missing == nil && hrv.signal.unit.rawValue == "ms")
        #expect(hrv.sources == [watch.key] && hrv.watch == .init(chosen: nil, inUse: watch.key) && !hrv.isIncomplete)
        let heart = try value(.sleepingHeartRate, 1, records)
        #expect(heart.value == 52 && heart.excluded == 1, "The reading while awake is left out")
        #expect(try value(.restingHeartRate, 1, records).value == 58)
        #expect(try value(.sleepDuration, 1, records).value == 8.5 * 60)
        let regular = (1...12).flatMap { fullNight($0) }
        #expect(try value(.sleepRegularity, 12, regular).value == 0)
    }

    @Test func eachReasonIsGiven() throws {
        func reason(_ signal: Signal, _ records: [HealthRecord]) throws -> MissingReason? {
            let v = try value(signal, 1, records)
            #expect(v.value == nil && v.used == 0 || signal == .sleepRegularity)
            return v.missing
        }
        let before = fullNight(0) + [reading(.restingHeartRate, 60, time(0, 1))]
        #expect(try reason(.sleepDuration, before) == .noSleep)
        #expect(try reason(.overnightHRV, before) == .noSleep)
        #expect(try reason(.sleepDuration, before + [sleep(time(1, 0), time(1, 7), .inBed)]) == .noSleep)
        #expect(try reason(.sleepDuration, before + [sleep(time(1, 4), time(1, 6))]) == .sleepTooShort)
        #expect(try reason(.sleepingHeartRate, before + [sleep(time(1, 9), time(1, 17))]) == .sleepOutsideWindow)
        #expect(try reason(.sleepingHeartRate, before + [sleep(time(1, 0), time(1, 7), .unspecified)]) == .noSleepStages)
        #expect(try reason(.sleepingHeartRate, before + [sleep(time(1, 0), time(1, 7))]) == .noSleepingHeartRate)
        #expect(try reason(.overnightHRV, before + [sleep(time(1, 0), time(1, 7))]) == .noOvernightHRV)
        #expect(try reason(.restingHeartRate, before) == .noRestingHeartRate)
        #expect(try reason(.sleepRegularity, before) == .sparseWindow)
        for signal in Signal.allCases { #expect(try reason(signal, [reading(.stepCount, 5, time(0, 9))]) == .metricMissing) }
        #expect(try reason(.overnightHRV, [sleep(time(1, 0), time(1, 7))]) == .metricMissing)
        // The first ever reading of a type can't explain an earlier day.
        #expect(try reason(.restingHeartRate, [reading(.restingHeartRate, 60, time(2, 1))]) == .metricMissing)
    }

    // MARK: The night

    @Test func nightLimits() throws {
        func duration(_ records: [HealthRecord]) throws -> Double? { try value(.sleepDuration, 1, records).value }
        // Exactly three hours, and a minute less.
        #expect(try duration([sleep(time(1, 3), time(1, 6))]) == 180)
        #expect(try duration([sleep(time(1, 3), time(1, 6).addingTimeInterval(-60))]) == nil)
        // A gap of 90 minutes joins, one more doesn't. The gap itself isn't sleep.
        #expect(try duration([sleep(time(1, 0), time(1, 3)), sleep(time(1, 4.5), time(1, 6))]) == 270)
        #expect(try duration([sleep(time(1, 0), time(1, 3)), sleep(time(1, 4.5).addingTimeInterval(60), time(1, 6))]) == 180)
        // Waking up from 03:00 to 15:00.
        for (hour, counts) in [(3.0, true), (2.99, false), (15, true), (15.01, false)] {
            #expect(try (duration([sleep(time(1, hour - 4), time(1, hour))]) != nil) == counts, "\(hour)")
        }
    }

    @Test func theLongestNightCountsThenTheLaterOne() throws {
        let short = sleep(time(1, 0), time(1, 3.5)), long = sleep(time(1, 6), time(1, 11))
        #expect(try value(.sleepDuration, 1, [short, long]).value == 300)
        // Equally long: the later one, which the heart rate tells apart.
        let hearts = [reading(.heartRate, 50, time(1, 1)), reading(.heartRate, 60, time(1, 7))]
        let equal = [sleep(time(1, 0), time(1, 3.5)), sleep(time(1, 6), time(1, 9.5))]
        #expect(try value(.sleepingHeartRate, 1, equal + hearts).value == 60)
        #expect(try value(.sleepingHeartRate, 1, Array(equal.reversed()) + hearts).value == 60)
    }

    @Test func overlapsCountOnceAndAwakeDoesnt() throws {
        // Two watches on one night, shifted by half an hour. The second one is mostly covered by the first.
        let both = [sleep(time(1, 0), time(1, 7)), sleep(time(1, 0.5), time(1, 7.5), .core, oldWatch), reading(.heartRate, 50, time(1, 1))]
        #expect(try value(.sleepDuration, 1, both).value == 420)
        // One source gives the whole night as asleep and also the time awake inside it.
        let inside = [sleep(time(1, 0), time(1, 7), .unspecified, thirdParty), sleep(time(1, 3), time(1, 3.5), .awake, thirdParty)]
        #expect(try value(.sleepDuration, 1, inside).value == 390)
        // A phone can't call the main watch's time awake sleep.
        let phoneSays = [sleep(time(1, 0), time(1, 3)), sleep(time(1, 3), time(1, 4), .awake), sleep(time(1, 4), time(1, 7)),
                         sleep(time(1, 2.9), time(1, 4.2), .unspecified, phone), reading(.heartRate, 50, time(1, 1))]
        #expect(try value(.sleepDuration, 1, phoneSays).value == 360)
    }

    /// Clocks go forward on 29 March 2026 in Berlin and back on 25 October.
    @Test func clockChanges() throws {
        for (from, to, hours) in [("2026-03-28 23:00", "2026-03-29 07:00", 7.0), ("2026-10-24 23:00", "2026-10-25 07:00", 9)] {
            let zone = "Europe/Berlin", wake = at(to, zone)
            let h = history([entry(sleep(at(from, zone), wake, zone: zone))])
            let day = LocalDay(wake, in: TimeZone(identifier: zone)!)
            let v = try #require(try DailyValues.rebuilt(h, days: day...day, now: end)[.sleepDuration, day])
            #expect(v.value == hours * 60 && v.timeZoneId == zone && v.isTimeZoneCertain)
        }
    }

    // MARK: High HRV readings

    /// Earlier nights, then a night with 50 ms and one of 200 ms.
    private func spike(nights: Int, readings: Int, spread: Double = 3, heartRate: Double = 60) throws -> DailyValue {
        var records: [HealthRecord] = [], left = readings
        for day in 1...nights {
            let count = left / (nights - day + 1)
            records += fullNight(day, hrv: (0..<count).map { 50 + spread * Double(($0 + day) % 5 - 2) })
            left -= count
        }
        #expect(left == 0)
        return try value(.overnightHRV, nights + 1, records + fullNight(nights + 1, hrv: [50, 200], heartRate: heartRate))
    }

    @Test func enoughHistoryIsNeededToJudgeAHighReading() throws {
        for (readings, nights, isJudged) in [(29, 20, false), (40, 13, false), (30, 14, true)] {
            let v = try spike(nights: nights, readings: readings)
            #expect(v.excluded == (isJudged ? 1 : 0) && v.value == (isJudged ? 50 : 125), "\(readings) from \(nights)")
        }
        // No spread to judge by: only the fixed limits.
        #expect(try spike(nights: 20, readings: 60, spread: 0).value == 125)
        // A low heart rate confirms the reading.
        #expect(try spike(nights: 20, readings: 60, heartRate: 50).value == 125)
    }

    /// The low heart rate only comes after the high reading.
    @Test func laterHeartRateConfirmsNothing() throws {
        var records = (1...20).flatMap { fullNight($0, hrv: [47, 50, 53]) }
        records += [sleep(time(21, 0), time(21, 7)), reading(.hrvSDNN, 200, time(21, 3)), reading(.hrvSDNN, 50, time(21, 5)),
                    reading(.heartRate, 65, time(21, 2.95)), reading(.heartRate, 45, time(21, 3.01))]
        #expect(try value(.overnightHRV, 21, records).value == 50)
    }

    /// Two sources within 15 seconds, one just before the high reading and the better one just after it.
    @Test func aLaterBetterSourceDoesntPushOutAnEarlierReading() throws {
        var records = (1...20).flatMap { fullNight($0, hrv: [47, 50, 53]) }
        records += [sleep(time(21, 0), time(21, 7)), reading(.hrvSDNN, 200, time(21, 3)), reading(.hrvSDNN, 50, time(21, 5)),
                    reading(.heartRate, 45, time(21, 3).addingTimeInterval(-5), phone)]
        #expect(try value(.overnightHRV, 21, records).value == 125)
        let later = reading(.heartRate, 65, time(21, 3).addingTimeInterval(5))
        #expect(try value(.overnightHRV, 21, records + [later]).value == 125)
    }

    /// Another watch becomes the main one of the night, but only by a reading after the high one.
    @Test func aLaterMainWatchDoesntJudgeAnEarlierReading() throws {
        var records = (1...20).flatMap { fullNight($0, hrv: [47, 50, 53]) }
        records += [sleep(time(21, 0), time(21, 7), .core, phone), reading(.hrvSDNN, 200, time(21, 3)), reading(.hrvSDNN, 50, time(21, 5)),
                    reading(.heartRate, 75, time(21, 3).addingTimeInterval(-10), oldWatch),
                    reading(.heartRate, 45, time(21, 3).addingTimeInterval(-5))]
        let before = try value(.overnightHRV, 21, records)
        #expect(before.value == 125 && before.watch.inUse == watch.key)
        let after = try value(.overnightHRV, 21, records + [reading(.heartRate, 60, time(21, 6), oldWatch)])
        #expect(after.value == 125 && after.watch.inUse == oldWatch.key)
    }

    @Test func fixedLimitsAndOtherExclusions() throws {
        let limits = try value(.overnightHRV, 1, fullNight(1, hrv: [4.9, 5, 300, 300.1]))
        #expect(limits.used == 2 && limits.excluded == 2 && limits.value == 152.5)

        let run = HealthRecord(WorkoutRecord(activity: "running", start: time(0, 21), end: time(0, 23), source: watch))
        let calm = HealthRecord(MindfulRecord(start: time(1, 4), end: time(1, 4.2), source: watch))
        let base = [sleep(time(0, 23.5), time(1, 7)), run, calm]
        // 90 minutes after the workout is enough, a minute less isn't.
        #expect(try value(.overnightHRV, 1, base + [reading(.hrvSDNN, 50, time(1, 0.5))]).value == 50)
        #expect(try value(.overnightHRV, 1, base + [reading(.hrvSDNN, 50, time(1, 0.48))]).missing == .noOvernightHRV)
        let during = try value(.overnightHRV, 1, base + [reading(.hrvSDNN, 50, time(1, 4.1))])
        #expect(during.missing == .noOvernightHRV && during.excluded == 1)
    }

    // MARK: Regularity

    /// Seven-hour nights whose middle is at these hours, on these days.
    private func nights(_ middles: [(day: Int, hour: Double)]) -> [HealthRecord] {
        middles.map { sleep(time($0.day, $0.hour - 3.5), time($0.day, $0.hour + 3.5)) }
    }

    @Test func regularityNeedsTenOfFourteenNights() throws {
        // Middles at 3:00 and 4:00 in turn: the centre is on one of them, so half are an hour away.
        let days = Array(1...14)
        func result(_ used: [Int], on day: Int = 14) throws -> DailyValue {
            try value(.sleepRegularity, day, nights(used.map { ($0, $0 % 2 == 0 ? 3 : 4) }))
        }
        #expect(try result(days).value == 30)
        #expect(try result(Array(days.suffix(10))).used == 10 && result(Array(days.suffix(10))).value != nil)
        let nine = try result(Array(days.suffix(9)))
        #expect(nine.value == nil && nine.used == 9 && nine.missing == .sparseWindow)
        // Missing nights don't pull in older ones: only 9 of these are in the 14 up to day 18.
        #expect(try result(Array(1...13), on: 18).used == 9)
        // The night itself counts, and no later one.
        #expect(try result(Array(1...20)).used == 14)
    }

    @Test func midnightIsNotAnEdge() throws {
        // Ten minutes apart, on both sides of midnight.
        #expect(DailyValuesTests.spread([1435, 5]) == 5)
        #expect(DailyValuesTests.spread([1430, 1435, 0, 5, 10]) == 5)
        #expect(DailyValuesTests.spread([10, 5, 1430, 0, 1435]) == 5)
        #expect(DailyValuesTests.spread([]) == nil)
        #expect(try value(.sleepRegularity, 12, nights((1...12).map { ($0, $0 % 2 == 0 ? 0.05 : -0.05) })).value.map { abs($0 - 3) < 0.001 } == true)
    }
    private static func spread(_ x: [Double]) -> Double? { DailyCalculation.circularSpread(x) }

    // MARK: Main watch and time zone

    @Test func eachNightUsesTheWatchOfItsTime() throws {
        // Both watches every night, except that the old one has nothing for a long time.
        var records: [HealthRecord] = []
        for day in 1...130 {
            records += fullNight(day, hrv: [50], heartRate: 60)
            if day <= 10 || day == 120 { records += fullNight(day, hrv: [80], heartRate: 40, oldWatch).filter { $0.metric != .heartRate } }
        }
        func choice(_ c: WatchChoice, _ day: Int) -> SettingChange { .init(name: .mainWatchChoice, value: c.note, date: time(day, 12)) }
        let settings = [choice(.chosen(oldWatch.key), 5), choice(.automatic, 125)]
        func hrv(_ day: Int) throws -> DailyValue { try value(.overnightHRV, day, records, settings: settings) }

        let automatic = try hrv(5)
        #expect(automatic.value == 50 && automatic.watch == .init(chosen: nil, inUse: watch.key), "Chosen after that night")
        let chosen = try hrv(6)
        #expect(chosen.value == 80 && chosen.sources == [oldWatch.key] && !chosen.watch.isFallback)
        // It has data in the last 90 days but not in this night, so another watch fills in.
        let quiet = try hrv(20)
        #expect(quiet.value == 50 && quiet.watch.inUse == oldWatch.key && quiet.sources == [watch.key])
        let gone = try hrv(119)
        #expect(gone.watch == .init(chosen: oldWatch.key, inUse: watch.key) && gone.watch.isFallback)
        #expect(try hrv(120).value == 80, "Back again without choosing again")
        #expect(try hrv(126).watch == .init(chosen: nil, inUse: watch.key))
    }

    /// One watch says the night ended at 06:00, the other at 08:00.
    @Test func aChoiceBetweenTwoEndsDoesntCount() throws {
        let records = [sleep(time(1, 0), time(1, 8)), sleep(time(1, 0), time(1, 6), .core, oldWatch),
                       sleep(time(1, 6), time(1, 9), .awake, oldWatch), reading(.heartRate, 60, time(0, 12))]
        func night(_ choices: [(Double, SampleSource)]) throws -> DailyValue {
            let settings = choices.map { SettingChange(name: .mainWatchChoice, value: $1.key, date: time(1, $0)) }
            let v = try value(.sleepDuration, 1, records, settings: settings)
            #expect(try value(.sleepDuration, 1, records.reversed(), settings: settings) == v)
            return v
        }
        let long = try night([(-9, watch)])
        #expect(long.value == 480 && long.watch == .init(chosen: watch.key, inUse: watch.key))
        let short = try night([(-9, watch), (5, oldWatch)])
        #expect(short.value == 360 && short.watch == .init(chosen: oldWatch.key, inUse: oldWatch.key))
        // Chosen after the earlier end: it doesn't count for this night, and that is said.
        let between = try night([(-9, watch), (7, oldWatch)])
        #expect(between.value == 480 && between.watch == .init(chosen: watch.key, inUse: watch.key, isAmbiguous: true))
        #expect(try night([(-9, watch), (8.5, oldWatch)]) == long)
        // The automatic watch changes in between too: at 06:00 only the old one had finished a reading.
        let automatic = try night([])
        #expect(automatic.value == 360 && automatic.watch == .init(chosen: nil, inUse: oldWatch.key, isAmbiguous: true))
        // Both say 08:00: a choice at 07:00 counts as usual.
        let same = try value(.sleepDuration, 1, [records[0], sleep(time(1, 0), time(1, 8), .core, oldWatch)],
                             settings: [.init(name: .mainWatchChoice, value: oldWatch.key, date: time(1, 7))])
        #expect(same.watch == .init(chosen: oldWatch.key, inUse: oldWatch.key))
    }

    /// A watch that only recorded sleep can be the main one.
    @Test func sleepAloneMakesAWatch() throws {
        let v = try value(.sleepDuration, 1, [sleep(time(1, 0), time(1, 7), .core, oldWatch), reading(.heartRate, 60, time(0, 12), phone)])
        #expect(v.watch.inUse == oldWatch.key)
    }

    @Test func aLaterZoneIsNeverBorrowed() throws {
        let records = [sleep(time(1, 0), time(1, 7)), sleep(time(2, 0), time(2, 7), zone: "Europe/Berlin")]
        #expect(try value(.sleepDuration, 1, records).timeZoneId == utc.identifier)
        #expect(try value(.sleepDuration, 2, records).timeZoneId == "Europe/Berlin")
        let day = first.advanced(by: 1)

        func zone(startedAt start: Date, _ settings: [SettingChange]) throws -> (String, Bool) {
            let h = RecordHistory(info: RecordInfo(startedAt: start, lastSync: start), entries: records.map { entry($0, seen: start) },
                                  settings: settings)
            let v = try #require(try DailyValues.rebuilt(h, days: day...day, now: end)[.sleepDuration, day])
            return (v.timeZoneId, v.isTimeZoneCertain)
        }
        let start = time(1, -5)
        #expect(try zone(startedAt: start, [.init(name: .timeZone, value: "Europe/Paris", date: start)]) == ("Europe/Paris", true))
        // Noted late, as before version 0.2-B part 2, or not at all.
        let late = SettingChange(name: .timeZone, value: "Europe/Paris", date: start.addingTimeInterval(20))
        #expect(try zone(startedAt: start, [late]) == ("Europe/Paris", false))
        #expect(try zone(startedAt: start, []) == (utc.identifier, false))
        // Nights from before the record started: the zone is a guess.
        let later = time(3, 0)
        #expect(try zone(startedAt: later, [.init(name: .timeZone, value: "Europe/Paris", date: later)]) == ("Europe/Paris", false))
    }

    // MARK: What was known

    private func asKnown(_ h: RecordHistory, _ day: Int, at time: Date) throws -> [DailyValue] {
        let d = first.advanced(by: day)
        return try DailyValues.asKnown(h, days: d...d, at: time).values
    }

    @Test func lateReadingsOnlyChangeRebuiltHistory() throws {
        let base = fullNight(1, hrv: [50]).map { entry($0) }
        let late = entry(reading(.hrvSDNN, 90, time(1, 5)), seen: time(3, 9))
        let before = try asKnown(history(base), 1, at: time(1, 12)), after = try asKnown(history(base + [late]), 1, at: time(1, 12))
        #expect(before == after && before[0].value == 50)
        #expect(try asKnown(history(base + [late]), 1, at: time(3, 9))[0].value == 70)
        let day = first.advanced(by: 1)
        #expect(try DailyValues.rebuilt(history(base + [late]), days: day...day, now: end)[.overnightHRV, day]?.value == 70)
        // Measured before waking up but not there yet.
        #expect(try asKnown(history(fullNight(1).map { entry($0, seen: time(1, 9)) }), 1, at: time(1, 8))[0].missing == .metricMissing)
    }

    @Test func aReplacedRestingHeartRate() throws {
        let new = entry(reading(.restingHeartRate, 55, time(1, 0.1), to: time(1, 20)), seen: time(2, 9))
        let mark = SampleLedger.Tombstone(metric: .restingHeartRate, day: first.advanced(by: 1), firstObservedAt: time(1, 20), deletedAt: time(2, 9))
        let h = history(fullNight(1).map { entry($0) } + [new], marks: [mark])
        let then = try asKnown(h, 1, at: time(1, 22)), now = try asKnown(h, 1, at: time(2, 9))
        let resting = 2
        #expect(then[resting].value == nil && then[resting].isIncomplete, "What it said then is gone")
        #expect(now[resting].value == 55 && !now[resting].isIncomplete)
        #expect(!then[0].isIncomplete && !then[3].isIncomplete, "Other signals don't depend on it")
        // Both still there: the one that arrived last.
        let old = entry(reading(.restingHeartRate, 60, time(1, 0.1), to: time(1, 20)), seen: time(1, 20))
        let both = try asKnown(history([old, new]), 1, at: time(2, 9))[resting]
        #expect(both.value == 55 && both.excluded == 1)
        // The one that covers more of the day is the newer version, also when the other one arrives later.
        let late = entry(reading(.restingHeartRate, 70, time(1, 0.1), to: time(1, 12)), seen: time(3, 9))
        #expect(try asKnown(history([old, new, late]), 1, at: time(4, 0))[resting].value == 55)
    }

    @Test func aDeletionMarksWhatDependedOnIt() throws {
        let entries = (1...30).flatMap { fullNight($0) }.map { entry($0) }
        func incomplete(_ metric: MetricType, deletedOn day: Int) throws -> [Signal] {
            let mark = SampleLedger.Tombstone(metric: metric, day: first.advanced(by: day), firstObservedAt: time(day, 8), deletedAt: time(40, 0))
            #expect(try asKnown(history(entries, marks: [mark]), 30, at: time(41, 0)).allSatisfy { !$0.isIncomplete })
            return try asKnown(history(entries, marks: [mark]), 30, at: time(30, 12)).filter(\.isIncomplete).map(\.signal)
        }
        #expect(try incomplete(.sleepAnalysis, deletedOn: 30) == Signal.allCases)
        #expect(try incomplete(.sleepAnalysis, deletedOn: 20) == [.overnightHRV, .sleepRegularity])
        #expect(try incomplete(.workouts, deletedOn: 30) == [.overnightHRV])
        #expect(try incomplete(.hrvSDNN, deletedOn: 5) == [.overnightHRV], "It may have decided what was too high")
        #expect(try incomplete(.stepCount, deletedOn: 30).isEmpty)
    }

    /// Watch B was chosen, and its only reading, 40 days old, is deleted.
    @Test func aLostReadingCanChangeTheWatch() throws {
        let resting = [reading(.restingHeartRate, 60, time(50, 1)), reading(.restingHeartRate, 70, time(50, 1), oldWatch)]
        let only = reading(.heartRate, 60, time(10, 9), oldWatch)
        let entries = (40...50).flatMap { fullNight($0) }.map { entry($0) } + resting.map { entry($0) }
        let choice = SettingChange(name: .mainWatchChoice, value: oldWatch.key, date: time(1, 0))
        func run(_ metric: MetricType, _ day: Int, chosen: Bool = true) throws -> DailyValue {
            let mark = SampleLedger.Tombstone(metric: metric, day: first.advanced(by: day), firstObservedAt: time(day, 9), deletedAt: time(60, 0))
            return try asKnown(history(entries, marks: [mark], settings: chosen ? [choice] : []), 50, at: time(51, 0))[2]
        }
        #expect(try asKnown(history(entries + [entry(only)], settings: [choice]), 50, at: time(51, 0))[2].value == 70)
        let lost = try run(.heartRate, 10)
        #expect(lost.value == 60 && lost.isIncomplete && lost.watch.isFallback)
        #expect(try run(.sleepAnalysis, 10).isIncomplete)
        // Neither could have changed anything: another type, or older than a newer reading of the watch in use.
        #expect(try run(.workouts, 10).isIncomplete == false)
        #expect(try run(.heartRate, 10, chosen: false).isIncomplete == false)
        #expect(try run(.heartRate, 50, chosen: false).isIncomplete)
    }

    /// The second watch only has heart rate and resting heart rate. Without access to heart rate, it no longer wins.
    @Test func aWatchHiddenByLostAccessStillCounts() throws {
        let records = fullNight(1) + [reading(.restingHeartRate, 60, time(1, 1)), reading(.restingHeartRate, 70, time(1, 1), oldWatch),
                                      reading(.heartRate, 65, time(1, 20), oldWatch)]
        let all = try value(.restingHeartRate, 1, records)
        #expect(all.value == 70 && !all.isIncomplete)
        var state = RecordState(metric: .heartRate)
        state.unavailableSince = time(4, 0)
        let some = try value(.restingHeartRate, 1, records, states: [state])
        #expect(some.value == 60 && some.isIncomplete)
        // Also when the second watch is only known by readings that can't be used.
        let one = try value(.restingHeartRate, 1, records.filter { $0.metric != .restingHeartRate || $0.source == watch }, states: [state])
        #expect(one.value == 60 && one.isIncomplete)
    }

    /// Only the last week can be read, so there is too little to judge the high reading by.
    @Test func lostNightsThatJudgeAReadingMarkIt() throws {
        let records = (1...20).flatMap { fullNight($0, hrv: [47, 50, 53]) } + fullNight(21, hrv: [50, 200], heartRate: 60)
        let states = [MetricType.hrvSDNN, .heartRate, .sleepAnalysis].map { metric in
            var state = RecordState(metric: metric)
            state.readableFrom = time(14, 0)
            return state
        }
        let all = try value(.overnightHRV, 21, records)
        #expect(all.value == 50 && !all.isIncomplete)
        let some = try value(.overnightHRV, 21, records, states: states)
        #expect(some.value == 125 && some.isIncomplete)
        // The night itself can be read in full.
        #expect(try value(.sleepingHeartRate, 21, records, states: states).isIncomplete == false)
        #expect(try value(.sleepDuration, 21, records, states: states).isIncomplete == false)
        #expect(try value(.sleepRegularity, 21, records, states: states).isIncomplete)
    }

    @Test func regularityKeepsTheOriginOfItsNights() throws {
        let records = (1...14).map { sleep(time($0, 0), time($0, 7), .core, $0 == 3 ? oldWatch : watch) }
        // The record starts on day 5, so the zone of earlier nights is a guess.
        let start = time(5, 12)
        let h = RecordHistory(info: RecordInfo(startedAt: start, lastSync: start), entries: records.map { entry($0, seen: max(start, $0.end)) },
                              settings: [.init(name: .timeZone, value: "UTC", date: start)])
        let days = first.advanced(by: 14)...first.advanced(by: 19)
        let all = try DailyValues.rebuilt(h, days: days, now: end)
        let v = try #require(all[.sleepRegularity, days.lowerBound])
        #expect(v.sources == [watch.key, oldWatch.key].sorted() && v.used == 14 && !v.isTimeZoneCertain)
        #expect(all[.sleepDuration, days.lowerBound]?.isTimeZoneCertain == true)
        let later = try #require(all[.sleepRegularity, days.upperBound])
        #expect(later.sources == [watch.key] && later.used == 9 && later.isTimeZoneCertain)
    }

    @Test func aTypeThatCannotBeReadOnlyStopsItsOwnSignals() throws {
        let records = (1...3).flatMap { fullNight($0) } + [reading(.restingHeartRate, 60, time(3, 1))]
        var state = RecordState(metric: .heartRate)
        state.unavailableSince = time(4, 0)
        let heart = try value(.sleepingHeartRate, 3, records, states: [state])
        #expect(heart.missing == .metricMissing && heart.isIncomplete)
        #expect(try value(.sleepDuration, 3, records, states: [state]).value == 480)
        #expect(try value(.sleepDuration, 3, records, states: [state]).isIncomplete == false)
        let hrv = try value(.overnightHRV, 3, records, states: [state])
        #expect(hrv.value == 50 && hrv.isIncomplete)
        // Readable again.
        state.unavailableSince = nil
        #expect(try value(.sleepingHeartRate, 3, records, states: [state]).value == 55)
        // Only recent history is shared.
        state.readableFrom = time(3, -12)
        #expect(try value(.sleepingHeartRate, 3, records, states: [state]).value == 55)
        #expect(try value(.sleepingHeartRate, 2, records, states: [state]).missing == .metricMissing)
    }

    @Test func nothingBeforeTheFirstImportIsComplete() throws {
        let day = first.advanced(by: 1), start = time(2, 0)
        func run(_ settings: [SettingChange], lastSync: Date? = nil, at time: Date) throws -> DailyValues {
            let h = RecordHistory(info: RecordInfo(startedAt: start, lastSync: lastSync),
                                  entries: fullNight(1).map { entry($0, seen: start) }, settings: settings)
            return try DailyValues.asKnown(h, days: day...day, at: time)
        }
        let done = SettingChange(name: .firstImport, value: "done", date: time(2, 1))
        #expect(throws: DailyValues.NotReady.beforeTheRecord) { try run([done], at: time(1, 23)) }
        #expect(throws: DailyValues.NotReady.firstImportUnfinished) { try run([], at: time(3, 0)) }
        #expect(throws: DailyValues.NotReady.firstImportUnfinished) { try run([done], at: time(2, 0.5)) }
        #expect(try run([done], at: time(2, 1))[.sleepDuration, day]?.value == 480)
        // A record from before this was noted.
        #expect(throws: DailyValues.NotReady.firstImportUnfinished) { try run([], lastSync: time(4, 0), at: time(3, 0)) }
        #expect(try run([], lastSync: time(4, 0), at: time(4, 0)).values.count == 5)
    }

    // MARK: The main test

    /// 100 made-up days with a change of watch, a trip, late readings and choices of a watch.
    private func variedHistory() -> RecordHistory {
        let days = 100, snapshot = SyntheticData.snapshot(days: days, endingAt: time(days, 0))
        var entries: [SampleLedger.Entry] = []
        for (i, record) in snapshot.records.enumerated() where Set(Signal.allCases.flatMap(\.inputs)).contains(record.metric) {
            var r = record
            // Fewer, so that the days can be calculated one by one quickly.
            if r.metric == .heartRate, i % 12 != 0 { continue }
            if r.source.isAppleWatchHardware { r.source = r.start < time(50, 12) ? oldWatch : watch }
            if r.metric == .sleepAnalysis, r.source.isAppleWatchHardware { r.timeZoneId = r.start > time(70, 12) && r.start < time(80, 12) ? "Europe/Berlin" : "UTC" }
            entries.append(entry(r, seen: r.end.addingTimeInterval(i % 7 == 0 ? 2 * 86_400 : 300)))
            // For some weeks, the new watch also records.
            if r.source == oldWatch, r.start > time(30, 12), r.metric != .restingHeartRate {
                var copy = r
                copy.id = UUID()
                copy.source = watch
                copy.start += 20
                copy.end += 20
                entries.append(entry(copy))
            }
        }
        let choices = [(35, WatchChoice.chosen(watch.key)), (40, .automatic), (90, .chosen(oldWatch.key))]
            .map { SettingChange(name: .mainWatchChoice, value: $0.1.note, date: time($0.0, 12)) }
        return history(entries, settings: choices)
    }

    /// Cut at the end of every day, calculate, and compare with the same day calculated from everything.
    @Test func noDayUsesLaterData() throws {
        let full = variedHistory(), all = first...first.advanced(by: 99)
        let rebuilt = try DailyValues.rebuilt(full, days: all, now: end)
        var found = Set<Signal>()
        for i in 0..<100 {
            let day = first.advanced(by: i), cut = time(i + 1, 0)
            // What the record had seen by then, whatever was added later.
            var short = full
            short.entries.removeAll { $0.firstObservedAt > cut }
            short.settings.removeAll { $0.date > cut }
            let known = try DailyValues.asKnown(full, days: day...day, at: cut)
            #expect(try DailyValues.asKnown(short, days: day...day, at: cut) == known, "Day \(i)")
            // The same for the time of measuring, with every reading seen at once.
            short = full
            short.entries.removeAll { $0.record.end > cut }
            short.settings.removeAll { $0.date > cut }
            let measured = try DailyValues.rebuilt(short, days: day...day, now: end)
            #expect(measured.values == Signal.allCases.map { rebuilt[$0, day] }, "Day \(i)")
            found.formUnion(known.values.filter { $0.value != nil }.map(\.signal))
        }
        #expect(found == Set(Signal.allCases))
        #expect(Set(rebuilt.values.compactMap(\.watch.inUse)) == [watch.key, oldWatch.key])
    }

    @Test func orderOfReadingDoesntMatter() throws {
        let h = variedHistory(), days = first...first.advanced(by: 99)
        let expected = try DailyValues.rebuilt(h, days: days, now: end)
        var other = h
        other.entries.reverse()
        #expect(try DailyValues.rebuilt(other, days: days, now: end) == expected)
        other.entries.shuffle()
        #expect(try DailyValues.rebuilt(other, days: days, now: end) == expected)
        // Asking for one day gives the same as asking for all.
        let day = first.advanced(by: 90)
        #expect(try DailyValues.rebuilt(h, days: day...day, now: end).values == expected.values.filter { $0.day == day })
    }

    /// On nights without anything unusual, the audit and this agree.
    @Test func matchesTheAuditOnPlainNights() throws {
        let snapshot = SyntheticData.snapshot(days: 60, endingAt: time(60, 0))
        let data = PreparedData(snapshot: snapshot)
        let values = try DailyValues.rebuilt(history(snapshot.records.map { entry($0) }), days: first...first.advanced(by: 59), now: end)
        for night in AuditEngine.nightlyValues(data) {
            #expect(values[.sleepingHeartRate, night.day]?.value == night.sleepHR, "\(night.day)")
        }
        for night in data.sleep.main {
            #expect(abs(values[.sleepDuration, night.wakeDate]!.value! - night.asleep.duration / 60) < 0.001)
        }
    }

    @Test func aYearIsQuick() throws {
        let snapshot = SyntheticData.snapshot(days: 365, endingAt: time(365, 0))
        let h = history(snapshot.records.map { entry($0) })
        var result: DailyValues?
        let took = try ContinuousClock().measure { result = try .rebuilt(h, days: first...first.advanced(by: 364), now: end) }
        print("MEASURED \(h.entries.count) records, 365 days of values in \(took)")
        #expect(result?.values.count == 365 * 5)
    }
}
