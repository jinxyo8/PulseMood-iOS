import Foundation
@testable import PulseMoodCore
import Testing

@Suite struct GradualChangeTests {
    private let first = LocalDay(at("2026-01-01 00:00"), in: utc)
    private func shift(_ size: Double) -> ChangeDetector.Shift { .init(recent: size, earlier: 0, size: size) }

    /// Feeds shifts day by day. Nil is a day that can't be judged.
    private func notes(_ sizes: [Double?], _ policy: ChangeParameters.GapPolicy = .pause) -> [ChangeDetector.Note] {
        var p = ChangeParameters()
        p.limit = 1
        p.gapPolicy = policy
        var detector = ChangeDetector(p)
        return sizes.enumerated().compactMap { detector.add($1.map(shift), on: $0) }
    }
    private func days(_ size: Double?, _ count: Int) -> [Double?] { .init(repeating: size, count: count) }

    // MARK: Counting

    @Test func fourteenNightsGiveOneNote() {
        #expect(notes(days(1, 13)).isEmpty)
        // Exactly at the limit counts.
        #expect(notes(days(1, 200)) == [.init(day: 13, since: 0, isRise: true, shift: shift(1))])
        #expect(notes(days(-1, 14)).map(\.isRise) == [false])
        #expect(notes(days(0.999, 100)).isEmpty)
        // One night below starts again, and then there can be another note.
        #expect(notes(days(1, 13) + [0.9] + days(1, 13)).isEmpty)
        #expect(notes(days(1, 14) + [0.9] + days(1, 14)).map(\.day) == [13, 28])
        // The other direction starts again too, with that night as the first.
        #expect(notes(days(1, 13) + days(-1, 14)) == [.init(day: 26, since: 13, isRise: false, shift: shift(-1))])
        #expect(notes(days(1, 14) + days(-1, 14)).map(\.isRise) == [true, false])
    }

    @Test func missingNights() {
        let three = days(1, 7) + days(nil, 3) + days(1, 7), four = days(1, 7) + days(nil, 4) + days(1, 7)
        #expect(notes(three).map(\.day) == [16] && notes(four).isEmpty)
        #expect(notes(three, .strict).isEmpty && notes(four, .permissive).map(\.day) == [17])
        #expect(notes(days(1, 7) + [nil] + days(1, 7), .strict).isEmpty)
        // Seven missing in all still fit into 21 days, eight don't: the first night is too long ago.
        let seven = days(1, 4) + days(nil, 3) + days(1, 4) + days(nil, 3) + days(1, 4) + [nil] + days(1, 2)
        #expect(notes(seven).map(\.day) == [20])
        let eight = days(1, 4) + days(nil, 3) + days(1, 4) + days(nil, 3) + days(1, 4) + [nil, nil] + days(1, 2)
        #expect(notes(eight).isEmpty && notes(eight + [1, 1]).isEmpty, "Each new night pushes an old one out")
        // A long gap doesn't tell the same change twice.
        for policy in ChangeParameters.GapPolicy.allCases {
            #expect(notes(days(1, 14) + days(nil, 30) + days(1, 30), policy).count == 1)
        }
    }

    // MARK: The two periods

    @Test func howManyValuesEachSideNeeds() {
        func result(recent: Int, earlier: Int) -> ChangeDetector.Shift? {
            // Day 89 always has a value. The others are missing from the start of each side.
            let old = (0..<60).map { $0 < 60 - earlier ? nil : Optional(Double($0 % 5)) }
            let new = (0..<30).map { $0 < 30 - recent ? nil : Optional(Double(10 + $0 % 5)) }
            return ChangeDetector.shift(old + new, at: 89) { RobustScale($0) }
        }
        #expect(result(recent: 20, earlier: 30) != nil && result(recent: 19, earlier: 30) == nil && result(recent: 20, earlier: 29) == nil)
        // Medians 12 and 2, spread 1.4826.
        let full = result(recent: 30, earlier: 60)!
        #expect(full.recent == 12 && full.earlier == 2 && abs(full.size - 10 / 1.4826) < 1e-12)
        let x: [Double?] = (0..<90).map { Double($0 % 5) }
        // Days before the row are the same as missing ones.
        for start in [0, 1, 20, 30, 31, 59, 60, 61, 89] {
            let short = ChangeDetector.shift(Array(x.dropFirst(start)), at: 89 - start) { RobustScale($0) }
            #expect(short == ChangeDetector.shift(days(nil, start) + x.dropFirst(start), at: 89) { RobustScale($0) })
            #expect((short != nil) == (start <= 30))
        }
        #expect(ChangeDetector.shift(x.dropLast() + [nil], at: 89) { RobustScale($0) } == nil, "No value that day")
        #expect(ChangeDetector.shift(days(5, 90), at: 89) { RobustScale($0) } == nil, "No spread")
    }

    // MARK: From daily values

    /// 200 days that rise by 20 on day 120. HRV rises by a factor instead.
    private func baselines(_ signal: Signal, days count: Int = 200, mode: DailyValues.Mode = .rebuilt, step: Double = 20,
                           _ change: (Int, inout DailyValue) -> Void = { _, _ in }) -> Baselines {
        var values: [DailyValue] = []
        for i in -90..<count {
            for s in Signal.allCases {
                var v = DailyValue(signal: s, day: first.advanced(by: i), value: nil, missing: .noSleep, isIncomplete: false, used: 14, excluded: 0,
                                   sources: [watch.key], watch: .init(chosen: nil, inUse: watch.key), timeZoneId: "UTC", isTimeZoneCertain: true)
                if s == signal, i >= 0 {
                    let x = 60 + Double(i % 5) * 4
                    v.value = i < 120 ? x : signal == .overnightHRV ? x * 1.8 : x + step
                    v.missing = nil
                    change(i, &v)
                }
                values.append(v)
            }
        }
        return Baselines(DailyValues(mode, asOf: at("2030-01-01 00:00"), values: values), first...first.advanced(by: count - 1), .init())
    }

    @Test func aLastingChangeIsNoted() throws {
        for signal in GradualChanges.signals {
            let notes = GradualChanges(baselines(signal)).notes
            let note = try #require(notes.first)
            #expect(notes.count == 1 && note.signal == signal && note.isRise && !note.mayBeWatch)
            // Half of the 30 days have to be past the step before the median moves, then 14 nights.
            #expect((first.advanced(by: 130)...first.advanced(by: 155)).contains(note.day) && note.since == note.day.advanced(by: -13))
            // Back in the unit of the signal.
            #expect(abs(note.earlier - 68) < 1e-9 && note.recent > note.earlier && note.recent <= 137)
        }
        #expect(GradualChanges(baselines(.restingHeartRate, step: -20)).notes.map(\.isRise) == [false])
        #expect(GradualChanges(baselines(.restingHeartRate, step: 0)).notes.isEmpty)
        #expect(GradualChanges(baselines(.sleepRegularity, step: 50)).notes.isEmpty, "Never for regularity")
    }

    @Test func anotherWatchMayExplainIt() {
        let changed = baselines(.restingHeartRate) { i, v in if i >= 120 { v.watch.inUse = oldWatch.key; v.sources = [oldWatch.key] } }
        #expect(GradualChanges(changed).notes.map(\.mayBeWatch) == [true])
        let phoneOnce = baselines(.restingHeartRate) { i, v in if i == 125 { v.sources = [phone.key] } }
        #expect(GradualChanges(phoneOnce).notes.map(\.mayBeWatch) == [true])
        // The main watch stays the same, but another one adds readings to some nights.
        func added(_ source: SampleSource) -> [Bool] {
            GradualChanges(baselines(.overnightHRV) { i, v in if i >= 120, i % 3 == 0 { v.sources = [watch.key, source.key] } }).notes.map(\.mayBeWatch)
        }
        #expect(added(oldWatch) == [true] && added(phone) == [false] && added(thirdParty) == [false])
        let longAgo = baselines(.restingHeartRate) { i, v in if i < 20 { v.sources = [phone.key] } }
        #expect(GradualChanges(longAgo).notes.map(\.mayBeWatch) == [false])
    }

    /// Later days change nothing, and a note keeps its day.
    @Test func laterDaysChangeNothing() {
        let all = GradualChanges(baselines(.sleepDuration, step: 24)).notes
        for count in 90...200 {
            #expect(GradualChanges(baselines(.sleepDuration, days: count, step: 24)).notes == all.filter { $0.day < first.advanced(by: count) })
        }
        #expect(all.count == 1)
    }

    /// The days asked for only choose which notes are returned.
    @Test(arguments: [[], [70, 71, 72, 80], Array(74...79)]) func theDaysAskedForDontMatter(missing: [Int]) throws {
        let start = at("2026-01-01 00:00"), now = at("2026-12-01 00:00")
        // 59 and 61 in turn, and 20 more from day 60 on.
        let entries = (0...120).filter { !missing.contains($0) }.map { i in
            let day = start.addingTimeInterval(Double(i) * 86_400)
            let value = 59 + Double(i % 2) * 2 + (i >= 60 ? 20 : 0)
            return SampleLedger.Entry(record: HealthRecord(q(.restingHeartRate, value, day, day.addingTimeInterval(80_000))),
                                      firstObservedAt: day.addingTimeInterval(81_000))
        }
        let begin = start.addingTimeInterval(-86_400)
        let history = RecordHistory(info: RecordInfo(startedAt: begin), entries: entries,
                                    settings: [.init(name: .timeZone, value: "UTC", date: begin), .init(name: .firstImport, value: "done", date: begin)])
        for mode in [DailyValues.Mode.rebuilt, .asKnown] {
            func notes(_ range: ClosedRange<Int>) throws -> [GradualChange] {
                let days = first.advanced(by: range.lowerBound)...first.advanced(by: range.upperBound)
                return GradualChanges(mode == .rebuilt ? try .rebuilt(history, days: days, now: now) : try .asKnown(history, days: days, at: now)).notes
            }
            let all = try notes(0...120)
            #expect(all.map(\.isRise) == [true])
            if missing.isEmpty { #expect(all.map(\.day) == [first.advanced(by: 87)]) }
            for from in Array(stride(from: 0, through: 120, by: 10)) + [87, 88, 89, 101] {
                #expect(try notes(from...120) == all.filter { $0.day >= first.advanced(by: from) })
                #expect(try notes(0...from) == all.filter { $0.day <= first.advanced(by: from) })
            }
        }
    }

    /// Values that aren't certain any more don't make a note in what was known then.
    @Test func incompleteValuesDontCount() {
        let change = { (i: Int, v: inout DailyValue) in if i >= 120 { v.isIncomplete = true } }
        #expect(GradualChanges(baselines(.restingHeartRate, mode: .asKnown, change)).notes.isEmpty)
        #expect(GradualChanges(baselines(.restingHeartRate, mode: .rebuilt, change)).notes.count == 1)
    }
}
