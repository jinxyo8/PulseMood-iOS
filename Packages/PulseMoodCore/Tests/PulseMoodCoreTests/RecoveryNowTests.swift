import Foundation
@testable import PulseMoodCore
import Testing

@Suite struct RecoveryNowTests {
    private let zone = TimeZone(identifier: "America/Los_Angeles")!
    private func at(_ text: String) -> Date { PulseMoodCoreTests.at(text, zone.identifier) }

    /// 60 nights that end on this day. The last ones can be missing.
    private func trends(upTo last: String, without missing: Int = 0, on now: String) -> Trends {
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
            return v
        }
        let baselines = Baselines(DailyValues(.rebuilt, asOf: .distantFuture, values: moved), LocalDay(number: start + 30)...LocalDay(number: end), .init())
        return Trends(Assessments(baselines), [], today: LocalDay(at(now), in: zone))
    }
    private func now(_ trends: Trends, _ time: String) -> RecoveryNow { RecoveryNow(trends, now: at(time), zone: zone) }

    // MARK: Which night

    @Test func lastNightThenItsDateThenNothing() throws {
        let done = trends(upTo: "2026-03-10 08:00", on: "2026-03-10 08:00")
        guard case .night(let night, isLast: true) = now(done, "2026-03-10 08:00") else { return #expect(Bool(false)) }
        #expect(night.day.description == "2026-03-10" && night.state != .notEnoughData)

        let nextDay = trends(upTo: "2026-03-11 08:00", without: 1, on: "2026-03-11 08:00")
        for time in ["2026-03-11 00:00", "2026-03-11 11:59"] {
            guard case .night(let night, isLast: false) = now(nextDay, time) else { #expect(Bool(false), "\(time)"); continue }
            #expect(night.day.description == "2026-03-10")
        }
        #expect(now(nextDay, "2026-03-11 12:00") == .nothingNew(.noSleep))
        #expect(now(trends(upTo: "2026-03-11 08:00", without: 2, on: "2026-03-11 08:00"), "2026-03-11 08:00") == .nothingNew(.noSleep), "Never the night before that")
    }

    // MARK: The snapshot

    private func snapshot(_ time: String = "2026-03-10 08:00", record: Int = 1, number: Int = 1) -> RecoverySnapshot {
        let day = String(time.prefix(10)) + " 08:00"
        return RecoverySnapshot(now(trends(upTo: day, on: day), time), record: record, number: number, healthReadAt: at(time), now: at(time), zone: zone)
    }

    @Test func goesOutOfDateByItself() throws {
        let s = snapshot()
        #expect(s.kind == .result && s.night?.description == "2026-03-10")
        #expect(s.datedFrom == at("2026-03-11 00:00") && s.validUntil == at("2026-03-11 12:00") && s.expiresAt == at("2026-03-12 08:00"))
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
        let s = RecoverySnapshot(now(empty, "2026-03-11 08:00"), record: 1, number: 1, healthReadAt: nil, now: at("2026-03-11 08:00"), zone: zone)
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
