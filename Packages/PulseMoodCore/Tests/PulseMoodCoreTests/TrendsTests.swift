import Foundation
@testable import PulseMoodCore
import Testing

@Suite struct TrendsTests {
    private let first = LocalDay(at("2026-01-01 00:00"), in: utc)

    /// 100 days with 30 different values that repeat, then one more day with this value.
    private func trends(_ signal: Signal = .restingHeartRate, last: Double?, before: (Int) -> Double? = { 50 + Double($0 % 30) },
                        change: (Int, inout DailyValue) -> Void = { _, _ in }) -> Trends {
        var values: [DailyValue] = []
        for i in -90...100 {
            for s in Signal.allCases {
                var v = DailyValue(signal: s, day: first.advanced(by: i), value: nil, missing: .noSleep, isIncomplete: false, used: 40, excluded: 0,
                                   sources: [watch.key], watch: .init(chosen: nil, inUse: watch.key), timeZoneId: "UTC", isTimeZoneCertain: true,
                                   utcOffset: 0, hasSleepStages: true, coveredQuarters: 4)
                if s == signal, i >= 0, let x = i == 100 ? last : before(i) { (v.value, v.missing) = (x, nil) }
                if s == signal { change(i, &v) }
                values.append(v)
            }
        }
        let baselines = Baselines(DailyValues(.rebuilt, asOf: at("2030-01-01 00:00"), values: values), first...first.advanced(by: 100), .init())
        return Trends(Assessments(baselines), GradualChanges(baselines).notes, today: first.advanced(by: 100))
    }
    private func standing(_ t: Trends, _ signal: Signal = .restingHeartRate) -> Standing { t[signal, t.today]!.standing }

    // MARK: Words for the comparison

    @Test func twentyAndEighty() {
        // The 30 days hold 50 to 79, each once, so 73 is at or above 24 of 30 and 55 at or above 6 of 30.
        #expect(standing(trends(last: 73)) == .higher && standing(trends(last: 72)) == .usual)
        #expect(standing(trends(last: 55)) == .lower && standing(trends(last: 56)) == .usual)
        #expect(standing(trends(last: 200)) == .higher && standing(trends(last: 1)) == .lower)
    }

    @Test func aValueLikeTheMedianIsUsual() {
        // 20 of 30 are 60, and so is today: nothing is above it, so its rank is 100.
        let tied = trends(last: 60) { $0 % 3 == 0 ? 50 : 60 }
        #expect(tied[.restingHeartRate, tied.today]?.baseline.comparison?.percentile.value == 100)
        #expect(standing(tied) == .usual)
        #expect(standing(trends(last: 61) { $0 % 3 == 0 ? 50 : 60 }) == .higher)
        #expect(standing(trends(.overnightHRV, last: 60) { $0 % 3 == 0 ? 50 : 60 }, .overnightHRV) == .usual, "Also on the scale of the logarithm")
        #expect(standing(trends(last: 60) { _ in 60 }) == .unavailable([.lowDispersion]))
        #expect(standing(trends(last: 90) { _ in 60 }) == .unavailable([.lowDispersion]), "No words without a spread")
    }

    @Test func wordsNeedReliability() {
        // Medium is enough.
        let noStages = trends(.sleepDuration, last: 79, change: { i, v in v.hasSleepStages = false })
        #expect(noStages[.sleepDuration, noStages.today]?.quality.level == .medium && standing(noStages, .sleepDuration) == .higher)
        let lowQuality = trends(.sleepingHeartRate, last: 79, change: { i, v in if i == 100 { v.used = 9 } })
        #expect(lowQuality[.sleepingHeartRate, lowQuality.today]?.quality.level == .low && standing(lowQuality, .sleepingHeartRate) == .notReliable)
        let newWatch = trends(last: 79, change: { i, v in if i >= 95 { (v.watch.inUse, v.sources) = (oldWatch.key, [oldWatch.key]) } })
        #expect(newWatch[.restingHeartRate, newWatch.today]?.confidence.level == .low && standing(newWatch) == .notReliable)
        // The numbers stay.
        #expect(newWatch.newest(.restingHeartRate)?.value == 79 && newWatch.newest(.restingHeartRate)?.baseline.month.median.value != nil)
        #expect(standing(trends(last: 79) { $0 < 90 ? nil : 50 + Double($0 % 30) }) == .unavailable([.insufficientBaseline]))
        #expect(standing(trends(.sleepRegularity, last: 79), .sleepRegularity) == .notCompared)
    }

    @Test func aMissingDayKeepsItsBaseline() {
        let t = trends(last: nil), today = t[.restingHeartRate, t.today]
        #expect(today?.value == nil && today?.baseline.month.median.value == 64.5 && today?.standing == .unavailable([.noValue]))
        let newest = t.newest(.restingHeartRate)
        #expect(newest?.baseline.day == t.today.advanced(by: -1), "An older value, and it says so")
        #expect(t.newest(.sleepDuration) == nil)
    }

    @Test func fewerDaysArePartOfMore() {
        let t = trends(last: 70, before: { 50 + Double($0 % 30) + ($0 > 60 ? 40 : 0) })
        let year = t.days(.restingHeartRate, last: 365), quarter = t.days(.restingHeartRate, last: 90)
        #expect(year.count == 101 && quarter.count == 90 && Array(year.suffix(90)) == quarter)
        #expect(t.days(.restingHeartRate, last: 30) == Array(quarter.suffix(30)) && quarter.last?.baseline.day == t.today)
        #expect(t.changes(.restingHeartRate, last: 365).count == 1 && t.changes(.restingHeartRate, last: 90) == t.changes(.restingHeartRate, last: 365))
        #expect(t.changes(.restingHeartRate, last: 1).isEmpty && t.changes(.overnightHRV, last: 365).isEmpty)
    }

    // MARK: How old a value is

    @Test func anOldNightIsNeverToday() {
        let day = LocalDay(at("2026-03-10 12:00"), in: utc)
        func recency(_ signal: Signal, _ time: String, _ zone: TimeZone = utc) -> Recency { Recency(signal, day, now: at(time), zone: zone) }
        #expect(recency(.overnightHRV, "2026-03-10 07:00") == .today && recency(.overnightHRV, "2026-03-10 23:59") == .today)
        #expect(recency(.overnightHRV, "2026-03-11 11:59") == .latestNight && recency(.overnightHRV, "2026-03-11 12:00") == .past)
        #expect(recency(.overnightHRV, "2026-03-12 01:00") == .past)
        // The iPhone's own clock counts: 04:00 in Tokyo is still the evening before in UTC.
        #expect(recency(.overnightHRV, "2026-03-10 19:00", TimeZone(identifier: "Asia/Tokyo")!) == .latestNight)
        // Resting heart rate belongs to a day, not to a night.
        #expect(recency(.restingHeartRate, "2026-03-10 07:00") == .todayMayChange && recency(.restingHeartRate, "2026-03-11 00:01") == .past)
    }

    // MARK: Looking back

    @Test func theEndOfADay() {
        let paris = TimeZone(identifier: "Europe/Paris")!, later = at("2027-01-01 00:00")
        func end(_ day: String, _ zone: TimeZone = paris) -> Date { Trends.cutoff(LocalDay(at(day + " 12:00"), in: utc), in: zone, now: later) }
        #expect(end("2026-03-28") == at("2026-03-29 00:00", "Europe/Paris"))
        // 23 hours in spring and 25 in autumn.
        #expect(end("2026-03-29").timeIntervalSince(end("2026-03-28")) == 23 * 3600)
        #expect(end("2026-10-25").timeIntervalSince(end("2026-10-24")) == 25 * 3600)
        // In Beirut, the clock skips midnight itself.
        let beirut = TimeZone(identifier: "Asia/Beirut")!
        #expect(LocalDay(end("2026-03-28", beirut), in: beirut) == LocalDay(at("2026-03-29 12:00"), in: utc))
        #expect(end("2026-05-01", TimeZone(identifier: "Pacific/Kiritimati")!) == at("2026-05-01 10:00"))
        #expect(Trends.cutoff(LocalDay(at("2026-05-01 12:00"), in: utc), in: utc, now: at("2026-05-01 09:30")) == at("2026-05-01 09:30"))
    }

    private func history(_ entries: [(day: Int, value: Double, seen: String)], started: String = "2026-02-01 08:00") -> RecordHistory {
        let start = at("2026-01-01 00:00")
        return RecordHistory(info: RecordInfo(startedAt: at(started)), entries: entries.map { e in
            let day = start.addingTimeInterval(Double(e.day) * 86_400)
            return .init(record: HealthRecord(q(.restingHeartRate, e.value, day, day.addingTimeInterval(80_000))), firstObservedAt: at(e.seen))
        }, settings: [.init(name: .timeZone, value: "UTC", date: at(started)), .init(name: .firstImport, value: "done", date: at("2026-02-01 09:00"))])
    }

    @Test func whatWasKnown() throws {
        // The reading of 5 February arrived two days late.
        let h = history((0..<35).map { ($0, 50 + Double($0 % 5), "2026-02-01 08:30") } + [(35, 80, "2026-02-07 09:00"), (36, 60, "2026-02-06 20:00")])
        let now = at("2026-02-10 09:00"), late = first.advanced(by: 35)
        #expect(try Trends.rebuilt(h, now: now, zone: utc)[.restingHeartRate, late]?.value == 80)
        #expect(try Trends.known(h, .restingHeartRate, on: late, in: utc, now: now).value == nil)
        let next = try Trends.known(h, .restingHeartRate, on: first.advanced(by: 36), in: utc, now: now)
        #expect(next.value == 60 && next.baseline.month.used == 29, "Its baseline doesn't have the late one either")
        #expect(throws: DailyValues.NotReady.beforeTheRecord) { try Trends.known(h, .restingHeartRate, on: first.advanced(by: 20), in: utc, now: now) }
        #expect(throws: DailyValues.NotReady.firstImportUnfinished) {
            try Trends.known(h, .restingHeartRate, on: first.advanced(by: 31), in: utc, now: at("2026-02-01 08:45"))
        }
        // Later on the day the import finished, there is an answer.
        #expect(try Trends.known(h, .restingHeartRate, on: first.advanced(by: 31), in: utc, now: now).baseline.day == first.advanced(by: 31))
    }

    // MARK: Keeping the results

    /// Holds a load until it is told to go on.
    private actor Gate {
        private var isOpen = false
        private var waiting: [CheckedContinuation<Void, Never>] = []
        private(set) var visitors = 0
        func pass() async {
            visitors += 1
            if !isOpen { await withCheckedContinuation { waiting.append($0) } }
        }
        func open() {
            isOpen = true
            waiting.forEach { $0.resume() }
            waiting = []
        }
    }

    @MainActor @Test func aChangeMeanwhileNeverShowsTheOldResult() async throws {
        let h = history([(35, 80, "2026-02-05 23:00")]), now = at("2026-02-10 09:00")
        for change in [{ (k: TrendsKeeper) in k.hold() }, { $0.invalidate(clearing: true) }, { $0.invalidate() }, { $0.cancel() }] {
            let keeper = TrendsKeeper(), gate = Gate()
            let running = Task { await keeper.update(now: now, zone: utc) { await gate.pass(); return h } }
            while await gate.visitors == 0 { await Task.yield() }
            #expect(keeper.isCalculating)
            change(keeper)
            await gate.open()
            await running.value
            #expect(keeper.trends == nil && keeper.problem == nil && !keeper.isCalculating)
            await keeper.update(now: now, zone: utc) { h }
            // On hold, nothing is calculated until the deletion is through.
            #expect((keeper.trends == nil) == keeper.isOnHold)
            keeper.release()
            await keeper.update(now: now, zone: utc) { h }
            #expect(keeper.trends?.newest(.restingHeartRate)?.value == 80)
        }
    }

    @MainActor @Test func theNewerCalculationWins() async {
        let old = history([(35, 80, "2026-02-05 23:00")]), new = history([(35, 70, "2026-02-05 23:00")]), now = at("2026-02-10 09:00")
        let keeper = TrendsKeeper(), gate = Gate()
        let running = Task { await keeper.update(now: now, zone: utc) { await gate.pass(); return old } }
        while await gate.visitors == 0 { await Task.yield() }
        keeper.invalidate()
        await keeper.update(now: now, zone: utc) { new }
        await gate.open()
        await running.value
        #expect(keeper.trends?.newest(.restingHeartRate)?.value == 70 && !keeper.isCalculating)
        // Up to date: nothing is read again until something changes or a day has passed.
        await keeper.update(now: now, zone: utc) { Issue.record("Read again"); return nil }
        keeper.resume(now: now.addingTimeInterval(3600), zone: utc)
        await keeper.update(now: now, zone: utc) { Issue.record("Read again"); return nil }
        keeper.resume(now: now.addingTimeInterval(86_400), zone: utc)
        await keeper.update(now: now.addingTimeInterval(86_400), zone: utc) { old }
        #expect(keeper.trends?.newest(.restingHeartRate)?.value == 80 && keeper.trends?.today == first.advanced(by: 41))
    }

    @MainActor @Test func whyThereIsNothing() async {
        let keeper = TrendsKeeper(), now = at("2026-02-10 09:00")
        await keeper.update(now: now, zone: utc) { nil }
        #expect(keeper.problem == .noRecord)
        var unfinished = history([])
        unfinished.settings.removeLast()
        keeper.invalidate()
        await keeper.update(now: now, zone: utc) { [unfinished] in unfinished }
        #expect(keeper.problem == .firstImportUnfinished)
        keeper.invalidate()
        await keeper.update(now: now, zone: utc) { throw CocoaError(.fileReadNoPermission) }
        #expect(keeper.problem == .failed)
        // Results are taken away at once when something is deleted, but stay while something is only added.
        keeper.invalidate()
        await keeper.update(now: now, zone: utc) { self.history([]) }
        #expect(keeper.problem == nil && keeper.trends != nil && keeper.trends?.newest(.restingHeartRate) == nil)
        keeper.invalidate()
        #expect(keeper.trends != nil)
        keeper.hold()
        #expect(keeper.trends == nil)
    }

    // MARK: Words

    private let english = TrendTexts(.english, locale: Locale(identifier: "en_GB")), chinese = TrendTexts(.chinese, locale: Locale(identifier: "zh_CN"))

    @Test func gradualChangeInWords() {
        var c = GradualChange(signal: .restingHeartRate, day: LocalDay(at("2026-03-12 00:00"), in: utc), since: first, isRise: true,
                              recent: 58, earlier: 54, size: 1, mayBeWatch: false)
        #expect(english.change(c) == ["In the 30 days ending 12 Mar 2026, your median resting heart rate was 58 bpm, compared with 54 bpm in the preceding 60 days."])
        c.mayBeWatch = true
        #expect(english.change(c).last == "A change in recording device may have contributed.")
        #expect(chinese.change(c) == ["截至 2026年3月12日 的 30 天内，你的静息心率中位数为 58 次/分，之前 60 天为 54 次/分。", "更换记录设备可能是原因之一。"])
        (c.recent, c.earlier) = (57.8, 58.3)
        #expect(english.change(c)[0].contains("57.8 bpm, compared with 58.3 bpm"), "Never the same number twice")
        c.signal = .sleepDuration
        (c.recent, c.earlier) = (425, 468)
        #expect(english.change(c)[0].contains("median sleep duration was 7 h 5 min, compared with 7 h 48 min"))
    }

    @Test func theMadeUpYear() throws {
        let now = at("2026-11-20 14:30", "America/New_York"), zone = TimeZone(identifier: "America/New_York")!
        let h = SyntheticData.history(on: now, zone: zone), t = try Trends.rebuilt(h, now: now, zone: zone)
        #expect(t.today == LocalDay(at("2026-11-20 12:00"), in: utc))
        #expect(t.newest(.overnightHRV).map { $0.baseline.day >= t.today.advanced(by: -3) } == true)
        #expect(t.newest(.restingHeartRate)?.baseline.day == t.today.advanced(by: -1), "Today's isn't complete yet")
        #expect(t.changes.map(\.signal) == [.restingHeartRate] && t.changes(.restingHeartRate, last: 30).map(\.isRise) == [true])
        #expect(try Trends.known(h, .overnightHRV, on: t.today.advanced(by: -5), in: zone, now: now).baseline.month.used > 14)
        #expect(throws: DailyValues.NotReady.beforeTheRecord) { try Trends.known(h, .overnightHRV, on: t.today.advanced(by: -220), in: zone, now: now) }
    }

    @Test func missingToday() {
        let t = trends(.sleepDuration, last: nil), today = t[.sleepDuration, t.today]
        #expect(english.missingNow(.sleepDuration, .past, today: today) == "Last night: No sleep was recorded.")
        #expect(english.missingNow(.sleepDuration, .latestNight, today: today) == nil, "Tonight's sleep may just not be over")
        #expect(chinese.missingNow(.restingHeartRate, .past, today: t[.restingHeartRate, t.today]) == "今天还没有数值。")
        #expect(english.device(watch.key) == "Watch7,5" && english.device(thirdParty.key) == "com.example.tracker" && english.device("x") == "x")
        #expect(english.shortDate(first) == "1 Jan" && chinese.shortDate(first) == "1月1日")
    }

    /// Every sentence exists in both languages, and none leaves a word of English in the Chinese ones.
    @Test func everySentenceInBothLanguages() {
        let t = trends(last: nil), day = t[.restingHeartRate, t.today]!
        var signals: [Trends.Day] = []
        for s in Signal.allCases { signals.append(trends(s, last: 60)[s, t.today]!) }
        func all(_ x: TrendTexts) -> [String] {
            var out = [x.notice, x.rebuiltNote, x.notKnown, x.incomplete, x.knownNote(t.today, isToday: true), x.knownNote(t.today, isToday: false)]
            out += [TrendsKeeper.Problem.noRecord, .firstImportUnfinished, .failed].flatMap { [x.problem($0).title, x.problem($0).text] }
            out += [ConfidenceTier.high, .medium, .low, .unknown].map(x.level)
            out += MissingReason.allCases.map(x.reason) + BaselineReason.allCases.map { x.reason($0, day.baseline.month) }
            for d in signals {
                let s = d.baseline.signal
                out += [x.name(s), x.about(s), x.value(61.4, s), x.usual(d.baseline), x.maturity(d.baseline.maturity), x.coverage(d.baseline.month)]
                out += [Recency.today, .todayMayChange, .latestNight, .past].map { x.recency($0, s, d.baseline.day) }
                out += [Standing.higher, .lower, .usual, .notReliable, .unavailable([.noValue]), .unavailable([.sparseWindow]), .notCompared].map { x.standing($0, d) }
                for w in AssessmentReason.Weakness.allCases { out += [x.reason(.weakness(w), d, .value), x.reason(.weakness(w), d, .comparison)] }
            }
            return out
        }
        let en = all(english), zh = all(chinese)
        #expect(en.count == zh.count && !en.contains(""))
        for (e, z) in zip(en, zh) {
            #expect(e.range(of: "\\p{Han}", options: .regularExpression) == nil, "\(e)")
            #expect(z.range(of: "\\p{Han}", options: .regularExpression) != nil, "\(z)")
            let words = z.replacingOccurrences(of: "PulseMood|Apple|iPhone|HRV|SDNN", with: "", options: .regularExpression)
            #expect(words.range(of: "[A-Za-z]{3,}", options: .regularExpression) == nil, "\(z)")
            for judging in ["good", "bad", "worse", "better", "healthy", "abnormal", "warning"] { #expect(!e.lowercased().contains(judging), "\(e)") }
            #expect(!z.contains("正常") && !z.contains("警告") && !z.contains("更差"))
        }
        #expect(english.standing(day.standing, day) == "No sleep was recorded.", "The reason the day has none")
        #expect(english.usual(day.baseline) == "Usual, last 30 days: 64 bpm" && english.value(425, .sleepDuration) == "7 h 5 min")
        #expect(english.axis(480, .sleepDuration) == "8 h" && chinese.axis(480, .sleepDuration) == "8 小时")
        #expect(english.axis(500, .sleepDuration) == "8 h 20 min" && english.axis(60, .restingHeartRate) == "60 bpm")
    }
}
