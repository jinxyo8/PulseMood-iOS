import Foundation
@testable import PulseMoodCore
import Testing

@Suite struct SuggestionTests {
    private typealias Night = (state: OvernightRecovery.State, certainty: ConfidenceTier)
    /// l less, L less with limited data, u usual, U usual with limited data, - no result.
    private func nights(_ text: String) -> [(state: OvernightRecovery.State, certainty: ConfidenceTier)] {
        text.map { c in
            switch c {
            case "l": (.less, .high)
            case "L": (.less, .medium)
            case "u": (.usual, .high)
            case "U": (.usual, .medium)
            default: (.notEnoughData, .unknown)
            }
        }
    }
    private func count(_ text: String, _ rule: SuggestionRule = .proposed) -> SuggestionCount {
        SuggestionCount(rule, nights(text), first: LocalDay(number: 0), counting: LocalDay(number: 0)...LocalDay(number: text.count - 1))
    }

    @Test(arguments: [
        ("lul", true, false), ("ull", true, false), ("lll", true, true), ("Lul", true, false), ("LLl", true, true),
        // One night alone, or an old one, is never enough.
        ("uul", false, false), ("llu", false, false), ("uuu", false, false),
    ]) func whichNights(text: String, proposed: Bool, stricter: Bool) {
        #expect(SuggestionRule.proposed.verdict(nights(text)) == (proposed ? .candidate : .nothing))
        #expect(SuggestionRule.stricter.verdict(nights(text)) == (stricter ? .candidate : .nothing))
    }

    /// A gap is never bridged, and limited data on the newest night isn't enough.
    @Test(arguments: ["l-l", "-ll", "ll-", "llL", "uuU", "ll", ""]) func notEligible(text: String) {
        #expect(SuggestionRule.proposed.verdict(nights(text)) == .notEligible)
    }

    @Test func pauseAndLimit() {
        // Every night from the third on is a candidate.
        let c = count(String(repeating: "l", count: 60))
        #expect(c.total == 60 && c.eligible == 58 && c.candidates == 58)
        // Days 2, 9, 16, 23, then not before day 32, because four were less than 30 days ago.
        #expect(c.suggestions.map(\.number) == [2, 9, 16, 23, 32, 39, 46, 53])
        #expect(c.inPause + c.overLimit + c.suggestions.count == c.candidates && c.overLimit == 2)
        #expect(c.longestWithout == 8)
        for s in c.suggestions { #expect(c.suggestions.count { $0 <= s && s.number - $0.number < 30 } <= 4) }
    }

    @Test func nothingAtAll() {
        let c = count("uuuuu-uul")
        #expect(c.eligible == 4 && c.candidates == 0 && c.suggestions.isEmpty && c.longestWithout == 9)
        #expect(count("lll", .stricter).suggestions.map(\.number) == [2])
    }

    /// The nights before the period help to judge its first one, but aren't counted.
    @Test func startOfThePeriod() {
        let c = SuggestionCount(.proposed, nights("lll"), first: LocalDay(number: 0), counting: LocalDay(number: 2)...LocalDay(number: 2))
        #expect(c.total == 1 && c.suggestions.map(\.number) == [2] && c.longestWithout == 0)
    }

    /// The same night gets the same answer in every period, because an earlier suggestion and its pause still count.
    @Test(arguments: [SuggestionRule.proposed, .stricter]) func thePeriodChangesNoAnswer(rule: SuggestionRule) {
        // Suggested on day 29, still paused on day 31.
        let text = String(repeating: "u", count: 27) + "llllluu"
        func part(_ days: ClosedRange<Int>, _ text: String) -> SuggestionCount {
            SuggestionCount(rule, nights(text), first: LocalDay(number: 0), counting: LocalDay(number: days.lowerBound)...LocalDay(number: days.upperBound))
        }
        let late = part(30...33, text)
        #expect(late.suggestions.isEmpty && late.candidates == 2 && late.inPause == 2 && late.longestWithout == 4 && late.eligible == 4)
        // Pauses and the limit, over a year.
        // The same nights in every run, with a long bad stretch that reaches the limit.
        let kinds = Array("llllllu-")
        let list: [Character] = (0..<365).map { i in
            let mixed: Int = (i * i * 31 + i * 17) % 101
            return i >= 200 && i < 280 ? "l" : kinds[mixed % 8]
        }
        let year = String(list), all = part(0...364, year)
        #expect(all.overLimit > 0 && all.inPause > 0)
        for days in [335...364, 275...364, 1...364, 0...300, 100...101] {
            let some = part(days, year)
            #expect(some.suggestions == all.suggestions.filter { days.contains($0.number) }, "\(year) \(days)")
            #expect(some.candidates == some.inPause + some.overLimit + some.suggestions.count && some.total == days.count)
        }
        #expect(part(0...150, year).suggestions == part(0...150, String(year.prefix(151))).suggestions)
    }

    /// With the whole path from readings.
    @Test func whatWasKnownThen() throws {
        let now = at("2026-06-01 09:00"), history = SyntheticData.history(on: now, zone: utc)
        let trends = try Trends.rebuilt(history, now: now, zone: utc)
        let year = SuggestionCount(.proposed, trends, last: 365)
        #expect(year.total == 365 && year.eligible > 0)
        // The button test needs one to look at.
        #expect(!year.suggestions.isEmpty)
        let today = trends.today, day = today.advanced(by: -10)
        func timing(_ day: LocalDay, _ history: RecordHistory) throws -> SuggestionCount.Timing { try SuggestionCount.timing(of: day, .proposed, in: history, now: now) }
        #expect(try timing(today.advanced(by: -210), history) == .beforeTheRecord)
        let then = try timing(day, history)
        #expect(then == .eligible || then == .notEligible)
        // Nothing arrived before the next day: the nights had no result by then.
        var late = history
        late.entries = history.entries.map { e in
            var e = e
            if e.record.end > at("2026-05-20 12:00"), e.record.end < at("2026-05-22 23:00") { e.firstObservedAt = at("2026-05-25 12:00") }
            return e
        }
        #expect(try timing(day, late) == .notEligible)
        // The first import wasn't over yet.
        var importing = history
        importing.settings = history.settings.map { $0.name == .firstImport ? .init(name: .firstImport, value: "done", date: at("2026-05-30 12:00")) : $0 }
        #expect(try timing(day, importing) == .beforeTheRecord)
        // A reading was deleted since. What it said then is gone, also when it only belongs to the nights compared with.
        for night in ["2026-05-21", "2026-05-05"] {
            var deleted = history
            let i = try #require(deleted.entries.firstIndex { $0.record.metric == .hrvSDNN && LocalDay($0.record.end, in: utc).description == night })
            let e = deleted.entries.remove(at: i)
            deleted.tombstones = [.init(metric: .hrvSDNN, day: LocalDay(e.record.end, in: utc), firstObservedAt: e.firstObservedAt, deletedAt: now)]
            #expect(try timing(day, deleted) == .unknown, "\(night)")
        }
    }

    /// Not while the app is away or locked. It is asked for again when the app is back.
    @MainActor @Test func onlyWhileTheAppIsOpen() async throws {
        let now = at("2026-06-01 09:00"), history = SyntheticData.history(on: now, zone: utc), keeper = TrendsKeeper()
        let days = [LocalDay(now, in: utc).advanced(by: -1), LocalDay(now, in: utc).advanced(by: -300)]
        #expect(await keeper.timings(of: days, .proposed, now: now, mayRun: false) { history } == nil)
        let attempt = keeper.attempt
        keeper.resume(now: now, zone: utc)
        #expect(keeper.attempt == attempt + 1)
        let made = try await #require(keeper.timings(of: days, .proposed, now: now, mayRun: true) { history }).get()
        #expect(made.count == 2 && made[0] != .beforeTheRecord && made[1] == .beforeTheRecord)
    }
}
