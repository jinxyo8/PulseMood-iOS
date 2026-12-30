import Foundation
@testable import PulseMoodCore
import Testing

@Suite struct RecoveryNowTests {
    private let zone = TimeZone(identifier: "America/Los_Angeles")!
    private func at(_ text: String) -> Date { PulseMoodCoreTests.at(text, zone.identifier) }

    /// 60 nights that end on this day. The last ones can be missing.
    private func trends(upTo last: String, without missing: Int = 0, on now: String, sleptIn slept: String? = nil, seenIn seen: TimeZone? = nil) -> Trends {
        let end = LocalDay(at(last), in: zone).number, start = end - 60
        var nights = (0...60).map { i in
            let x = (Double(i * 7 % 30) + 0.5) / 30 * 2.7 - 1.35
            return MadeUpNight((hrv: exp(4 + x / 10), heartRate: 60 + 2 * x, sleep: 420 + 20 * x))
        }
        for i in 0..<missing { nights[60 - i].values = nil }
        // Made-up days start at 0, so they are moved to the wanted dates.
        let daily = DailyValues.madeUp(nights), moved = daily.values.map { v in
            var v = v
            v.day = v.day.advanced(by: start)
            v.timeZoneId = slept ?? zone.identifier
            return v
        }
        let baselines = Baselines(DailyValues(.rebuilt, asOf: .distantFuture, values: moved), LocalDay(number: start + 30)...LocalDay(number: end), .init())
        return Trends(Assessments(baselines), [], today: LocalDay(at(now), in: seen ?? zone))
    }
    private func now(_ trends: Trends, _ time: String) -> RecoveryNow { RecoveryNow(trends, now: at(time), zone: zone) }

    // MARK: Which night

    @Test func lastNightThenItsDateThenNothing() throws {
        let done = trends(upTo: "2026-03-10 08:00", on: "2026-03-10 08:00")
        guard case .night(let night, _) = now(done, "2026-03-10 08:00") else { return #expect(Bool(false)) }
        #expect(night.day.description == "2026-03-10" && night.state != .notEnoughData)

        let nextDay = trends(upTo: "2026-03-11 08:00", without: 1, on: "2026-03-11 08:00")
        for time in ["2026-03-11 00:00", "2026-03-11 11:59"] {
            guard case .night(let night, let times) = now(nextDay, time) else { #expect(Bool(false), "\(time)"); continue }
            #expect(night.day.description == "2026-03-10" && times.datedFrom == at("2026-03-11 00:00"))
        }
        #expect(now(nextDay, "2026-03-11 12:00") == .nothingNew(.noSleep))
        #expect(now(trends(upTo: "2026-03-11 08:00", without: 2, on: "2026-03-11 08:00"), "2026-03-11 08:00") == .nothingNew(.noSleep), "Never the night before that")
    }

    // MARK: Travelling

    /// The night keeps the clock of the place where it ended, wherever and however often it is calculated again.
    @Test(arguments: [("Asia/Tokyo", "America/Los_Angeles"), ("America/Los_Angeles", "Asia/Tokyo")])
    func anotherTimeZoneMovesNothing(slept: String, seen: String) throws {
        func there(_ text: String) -> Date { PulseMoodCoreTests.at(text, slept) }
        let here = TimeZone(identifier: seen)!, midnight = there("2026-03-11 00:00"), noon = there("2026-03-11 12:00"), end = there("2026-03-12 00:00")
        var wasShown = 0
        for hours in stride(from: 0.0, through: 60, by: 1) {
            let time = there("2026-03-10 07:00").addingTimeInterval(hours * 3600), today = LocalDay(time, in: here)
            // As it would be rebuilt then: only days up to today.
            let last = min(today, LocalDay(number: LocalDay(there("2026-03-10 07:00"), in: TimeZone(identifier: slept)!).number))
            guard last.description == "2026-03-10" else { continue }
            let made = trends(upTo: "2026-03-10 12:00", on: "2026-03-10 12:00", sleptIn: slept)
            let result = RecoveryNow(Trends(made.assessments, [], today: today), now: time, zone: here)
            guard case .night(let night, let times) = result else {
                #expect(time >= noon || today > night0.advanced(by: 1), "\(time)")
                continue
            }
            wasShown += 1
            #expect(time < noon && night.day == night0)
            #expect((times.datedFrom, times.validUntil, times.expiresAt) == (midnight, noon, end))
            let s = RecoverySnapshot(result, record: 1, number: 1, healthReadAt: time, now: time)
            #expect(s.expiresAt == end && s.phase(at: time) == (time < midnight ? .lastNight : .dated))
        }
        #expect(wasShown > 10)
    }
    private var night0: LocalDay { LocalDay(at("2026-03-10 12:00"), in: zone) }

    // MARK: The snapshot

    private func snapshot(_ time: String = "2026-03-10 08:00", record: Int = 1, number: Int = 1) -> RecoverySnapshot {
        let day = String(time.prefix(10)) + " 08:00"
        return RecoverySnapshot(now(trends(upTo: day, on: day), time), record: record, number: number, healthReadAt: at(time), now: at(time))
    }

    @Test func goesOutOfDateByItself() throws {
        let s = snapshot()
        #expect(s.kind == .result && s.night?.description == "2026-03-10")
        #expect(s.datedFrom == at("2026-03-11 00:00") && s.validUntil == at("2026-03-11 12:00") && s.expiresAt == at("2026-03-12 00:00"))
        #expect(s.phase(at: at("2026-03-10 23:59")) == .lastNight)
        #expect(s.phase(at: at("2026-03-11 00:00")) == .dated && s.phase(at: at("2026-03-11 11:59")) == .dated)
        #expect(s.phase(at: at("2026-03-11 12:00")) == .nothingNew && s.phase(at: .distantFuture) == .nothingNew)
        #expect(s.phase(at: at("2026-03-01 12:00")) == .nothingNew, "A clock that was set back")
        #expect(s.changes(after: at("2026-03-10 08:00")) == [s.datedFrom, s.validUntil])
        #expect(s.changes(after: at("2026-03-11 06:00")) == [s.validUntil] && s.changes(after: at("2026-03-11 12:00")).isEmpty)
    }

    /// The day of a clock change is 23 or 25 hours long.
    @Test func clockChange() {
        for day in ["2026-03-07", "2026-10-31"] {
            let s = snapshot(day + " 09:00"), next = LocalDay(at(day + " 09:00"), in: zone).advanced(by: 1).description
            #expect(s.datedFrom == at(next + " 00:00") && s.validUntil == at(next + " 12:00"))
        }
    }

    @Test func anOlderOneNeverComesBack() {
        let a = snapshot(record: 100, number: 5), b = snapshot(record: 100, number: 6)
        #expect(b.replaces(a) && !a.replaces(b) && !a.replaces(a) && a.replaces(nil))
        // Everything deleted: nothing of the old record counts, whatever its number.
        let gone = RecoverySnapshot.cleared(record: 200, number: 7, now: at("2026-03-10 09:00"))
        #expect(gone.replaces(b) && !snapshot(record: 100, number: 99).replaces(gone))
        #expect(gone.phase(at: at("2026-03-10 09:00")) == .nothingNew && gone.night == nil && gone.state == nil && gone.readings.isEmpty)
        // Only switched off: the same record may send again.
        let off = RecoverySnapshot.cleared(record: 100, number: 7, now: at("2026-03-10 09:00"))
        #expect(off.replaces(b) && snapshot(record: 100, number: 8).replaces(off))
        let time = at("2026-03-10 09:00")
        #expect(RecoverySnapshot.number(after: 0, now: time) == Int(time.timeIntervalSince1970))
        #expect(RecoverySnapshot.number(after: Int(time.timeIntervalSince1970) + 50, now: time) == Int(time.timeIntervalSince1970) + 51)
    }

    /// Only codes, dates and running numbers.
    @Test func holdsNoMeasuredValue() throws {
        let s = snapshot(), data = try s.encoded()
        #expect(try RecoverySnapshot.decode(data) == s)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["schema", "record", "number", "kind", "rules", "night", "state", "certainty", "readings", "causes",
                                     "healthReadAt", "madeAt", "datedFrom", "validUntil", "expiresAt"])
        let readings = try #require(object["readings"] as? [[String: Any]])
        #expect(readings.map { $0["signal"] as? String } == ["overnightHRV", "sleepingHeartRate", "sleepDuration"])
        #expect(readings.allSatisfy { Set($0.keys).isSubset(of: ["signal", "direction"]) && ($0["direction"] ?? "similar") is String })
        #expect(data.count < 2000)
    }

    @Test func oneFromALaterVersion() throws {
        #expect(throws: RecoverySnapshot.Newer.self) { try RecoverySnapshot.decode(Data(#"{"schema":2,"state":"something new"}"#.utf8)) }
        #expect(throws: DecodingError.self) { try RecoverySnapshot.decode(Data(#"{"schema":1,"state":"something new"}"#.utf8)) }
    }

    @Test func noNight() {
        let empty = trends(upTo: "2026-03-11 08:00", without: 2, on: "2026-03-11 08:00")
        let s = RecoverySnapshot(now(empty, "2026-03-11 08:00"), record: 1, number: 1, healthReadAt: nil, now: at("2026-03-11 08:00"))
        #expect(s.kind == .unavailable && s.phase(at: at("2026-03-11 08:00")) == .nothingNew && s.changes(after: .distantPast).isEmpty)
        #expect(!s.isUsable(at: at("2026-03-11 08:00")) && snapshot().isUsable(at: at("2026-03-10 09:00")))
    }

    @Test func words() {
        let day = LocalDay(at("2026-03-10 08:00"), in: zone)
        for language in ReportLanguage.allCases {
            let w = RecoveryTexts(language), locale = Locale(identifier: language == .chinese ? "zh-Hans" : "en_US")
            var all = OvernightRecovery.State.allCases.map(w.meaning) + [w.limitedData, w.noNewNight, w.comparedWith, w.nightsVary]
            all += [true, false].map { w.night(day, isLast: $0, locale: locale) }
            for s in [Signal.overnightHRV, .sleepDuration] { all += ([nil] + OvernightRecovery.Direction.allCases).map { w.direction($0, s) } }
            #expect(!all.contains(""))
            #expect(all.allSatisfy { ($0.range(of: "\\p{Han}", options: .regularExpression) != nil) == (language == .chinese) }, "\(all)")
        }
        #expect(RecoveryTexts(.english).night(day, isLast: false, locale: Locale(identifier: "en_US")) == "Night to Mar 10")
    }
}
