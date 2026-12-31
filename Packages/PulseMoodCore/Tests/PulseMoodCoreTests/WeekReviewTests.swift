import Foundation
@testable import PulseMoodCore
import Testing

@Suite struct WeekReviewTests {
    private let la = TimeZone(identifier: "America/Los_Angeles")!
    private func note(_ word: MoodWord, _ time: String, _ zone: String = "America/Los_Angeles", text: String = "", labels: [MoodLabel] = []) -> MoodNote {
        let z = TimeZone(identifier: zone)!
        return MoodNote(word, labels: labels, text: text, at: at(time, zone), in: z, now: at("2027-01-01 12:00"))
    }
    private func book(_ notes: [MoodNote]) -> MoodBook { var b = MoodBook(); notes.forEach { b.put($0) }; return b }
    private func day(_ text: String) -> LocalDay { LocalDay(at(text + " 12:00"), in: utc) }

    @Test func weeksBeginOnMonday() {
        #expect(WeekReview.monday(day("2026-06-08")).description == "2026-06-08")
        #expect(WeekReview.monday(day("2026-06-14")).description == "2026-06-08")
        #expect(WeekReview.monday(LocalDay(number: -1)).number == -3 && WeekReview.monday(LocalDay(number: 0)).number == -3)
        let b = book([note(.calm, "2026-06-14 23:59"), note(.calm, "2026-06-15 00:01"), note(.calm, "2026-05-01 09:00")])
        // Only finished weeks, without the empty ones in between.
        #expect(WeekReview.weeks(b, nil, today: day("2026-06-21")).map(\.lowerBound.description) == ["2026-06-08", "2026-04-27"])
        #expect(WeekReview.weeks(b, nil, today: day("2026-06-22")).map(\.lowerBound.description) == ["2026-06-15", "2026-06-08", "2026-04-27"])
    }

    /// Several notes on one day count once for each word, and a day can count for several words.
    @Test func countsDaysNotNotes() throws {
        let own = try #require(MoodLabel(own: "Garden"))
        let b = book([
            note(.calm, "2026-06-08 09:00", labels: [.init(.work)]), note(.calm, "2026-06-08 12:00", labels: [.init(.work), own]), note(.anxious, "2026-06-08 20:00"),
            note(.anxious, "2026-06-10 20:00", labels: [own]), note(.wired, "2026-06-14 23:50", labels: [own]), note(.calm, "2026-06-15 00:10"),
        ])
        let week = WeekReview(day("2026-06-08")...day("2026-06-14"), b, nil)
        #expect(week.noted.notes == 5 && week.noted.days == 3 && !week.noted.isEnough && week.measured == nil)
        #expect(week.noted.words == [.calm: 1, .anxious: 2, .wired: 1])
        #expect(week.noted.sortedLabels.map(\.label) == [own, .init(.work)] && week.noted.sortedLabels.map(\.days) == [3, 1])
        #expect(WeekReview(day("2026-06-08")...day("2026-06-14"), book(b.notes + [note(.calm, "2026-06-09 09:00")]), nil).noted.isEnough)
    }

    /// The week the clocks change, and a flight over the date line.
    @Test func clockChangesAndFlights() {
        let dst = book([note(.calm, "2026-03-08 23:30"), note(.calm, "2026-03-09 00:30"), note(.calm, "2026-11-01 23:30"), note(.calm, "2026-11-02 00:30")])
        #expect(WeekReview(day("2026-03-02")...day("2026-03-08"), dst, nil).noted.days == 1)
        #expect(WeekReview(day("2026-10-26")...day("2026-11-01"), dst, nil).noted.days == 1)
        // Sunday evening in Los Angeles is Monday in Tokyo. Each keeps its own day.
        let flight = book([note(.drained, "2026-06-14 20:00"), note(.wired, "2026-06-15 13:00", "Asia/Tokyo")])
        #expect(WeekReview(day("2026-06-08")...day("2026-06-14"), flight, nil).noted.words == [.drained: 1])
        #expect(WeekReview(day("2026-06-15")...day("2026-06-21"), flight, nil).noted.words == [.wired: 1])
    }

    private static let trends: Trends = {
        var nights = (0...80).map { i in
            let x = Double(i * 7 % 30) / 10 - 1.5
            return MadeUpNight((hrv: exp(4 + x / 10), heartRate: 60 + 2 * x, sleep: 420 + 20 * x))
        }
        // The week from Monday, day 60, has five nights. The next has three.
        for i in [61, 63, 68, 69, 70, 71] { nights[i].values = nil }
        return Trends(Assessments.madeUp(nights, days: 40...80), [], today: LocalDay(number: 80))
    }()

    @Test func countsNightsApartFromNotes() throws {
        let monday = LocalDay(number: 60)
        #expect(WeekReview.monday(monday) == monday)
        let first = WeekReview(monday...monday.advanced(by: 6), MoodBook(), Self.trends), m = try #require(first.measured)
        #expect(m.nights == 5 && m.isEnough && !first.noted.isEnough && m.causes == [.noSleep: 2] && m.without == 2 && m.notCalculated == 0)
        #expect(m.states.values.reduce(0, +) == 5 && m.states[.notEnoughData] == nil)
        for signal in OvernightRecovery.signals { #expect(m.directions[signal]?.values.reduce(0, +) == 5) }
        let second = try #require(WeekReview(monday.advanced(by: 7)...monday.advanced(by: 13), MoodBook(), Self.trends).measured)
        #expect(second.nights == 3 && second.without == 4 && !second.isEnough)
        for signal in OvernightRecovery.signals { #expect(m.available(signal) == 5) }
        // Day 40 is where the calculated history begins, in the middle of a week.
        let edge = try #require(WeekReview(LocalDay(number: 39)...LocalDay(number: 45), MoodBook(), Self.trends).measured)
        #expect(edge.notCalculated == 1 && edge.nights + edge.without == 6)
        #expect(WeekReview(LocalDay(number: 4)...LocalDay(number: 10), MoodBook(), Self.trends).measured == nil)
    }

    /// Notes never change what was measured, and nights never change what was noted.
    @Test func theTwoPartsDontTouch() {
        let week = LocalDay(number: 60)...LocalDay(number: 66)
        let notes = book((60...66).map { MoodNote(.anxious, at: Date(timeIntervalSince1970: Double($0) * 86_400 + 40_000), in: utc, now: .now) })
        let both = WeekReview(week, notes, Self.trends)
        #expect(both.measured == WeekReview(week, MoodBook(), Self.trends).measured && both.noted == WeekReview(week, notes, nil).noted)
        #expect(both.noted.words == [.anxious: 7])
    }

    // MARK: The export

    @Test func exportLeavesOwnWordsOut() throws {
        let own = try #require(MoodLabel(own: "Garden")), other = try #require(MoodLabel(own: "Choir"))
        let notes = [note(.calm, "2026-06-08 09:05", text: "secret, \"quoted\"\nline", labels: [.init(.work), own, other]), note(.wired, "2026-06-09 21:00", "Asia/Tokyo", text: "=1+1")]
        let short = MoodExport(notes, ownWords: false, .english), text = String(decoding: short.csv, as: UTF8.self)
        #expect(short.rows == [["2026-06-08", "09:05", "America/Los_Angeles", "Calm", "Work; (own label)", "yes"], ["2026-06-09", "21:00", "Asia/Tokyo", "Wired", "", "yes"]])
        for word in ["secret", "Garden", "Choir", "=1"] { #expect(!text.contains(word)) }
        let full = String(decoding: MoodExport(notes, ownWords: true, .chinese).csv, as: UTF8.self)
        #expect(full.contains("\"secret, \"\"quoted\"\"\nline\"") && full.contains(",'=1+1\r\n") && full.contains("工作；Garden；Choir") && full.hasPrefix("\u{FEFF}日期,"))
    }

    @Test func wordsInBothLanguages() {
        for language in ReportLanguage.allCases {
            let w = MoodTexts(language)
            #expect(Set(MoodWord.allCases.map(w.name)).count == 5 && Set(MoodLabel.offered.map(w.name)).count == 7)
            for word in ["because", "cause", "due to", "因为", "导致", "由于"] { #expect(!w.noLink.lowercased().contains(word)) }
        }
    }
}
