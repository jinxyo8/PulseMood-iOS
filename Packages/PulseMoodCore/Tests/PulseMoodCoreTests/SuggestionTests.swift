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

    /// With the whole path from readings: before the record nobody can say, and data that comes later is late.
    @Test func couldItHaveComeInTime() throws {
        let now = at("2026-06-01 09:00"), history = SyntheticData.history(on: now, zone: utc)
        let trends = try Trends.rebuilt(history, now: now, zone: utc)
        let year = SuggestionCount(.proposed, trends, last: 365)
        #expect(year.total == 365 && year.eligible > 0)
        // The button test needs one to look at.
        #expect(!year.suggestions.isEmpty)
        let started = history.info.startedAt
        for ago in [1, 2, 3, 10, 200] {
            let day = trends.today.advanced(by: -ago)
            let timing = try SuggestionCount.timing(of: day, .proposed, in: history, now: now)
            if day < LocalDay(started, in: utc) { #expect(timing == .beforeTheRecord) } else { #expect(timing != .beforeTheRecord) }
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
