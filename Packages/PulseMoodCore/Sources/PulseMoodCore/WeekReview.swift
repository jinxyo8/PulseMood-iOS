import Foundation

/// One finished week, Monday to Sunday: what the user noted and what the watch measured, next to each other.
/// It never compares the two and never looks for a link. Rules: docs/algorithms/mood-notes.md.
public struct WeekReview: Hashable, Sendable {
    /// Days with a note, and separately nights with a result, before anything more is said.
    public static let needed = 4

    public let days: ClosedRange<LocalDay>
    public let noted: Noted
    /// Nil when nothing could be calculated for this week.
    public let measured: Measured?

    public struct Noted: Hashable, Sendable {
        public var notes = 0
        public var days = 0
        /// Days on which the word appears at least once. A day can count for several words.
        public var words: [MoodWord: Int] = [:]
        public var labels: [MoodLabel: Int] = [:]
        public var isEnough: Bool { days >= WeekReview.needed }

        /// The most frequent first, then in the order of the lists.
        public var sortedLabels: [(label: MoodLabel, days: Int)] {
            func place(_ l: MoodLabel) -> (Int, String) { (l.known.flatMap(MoodLabel.Known.allCases.firstIndex) ?? .max, l.own ?? "") }
            return labels.map { ($0.key, $0.value) }.sorted { a, b in a.1 == b.1 ? place(a.0) < place(b.0) : a.1 > b.1 }
        }
    }

    public struct Measured: Hashable, Sendable {
        /// Nights with a result, by the day of waking up.
        public var nights = 0
        /// Nights that were looked at and have none.
        public var without = 0
        /// Days of the week outside the calculated history. Nothing is known about them.
        public var notCalculated = 0
        public var states: [OvernightRecovery.State: Int] = [:]
        /// Of the nights with a result, how each signal compared with the 30 nights before it.
        public var directions: [Signal: [OvernightRecovery.Direction: Int]] = [:]
        /// Why other nights have none. One night can have several causes.
        public var causes: [OvernightRecovery.Cause: Int] = [:]
        public var isEnough: Bool { nights >= WeekReview.needed }

        /// Of the nights with a result, those on which this signal could be compared.
        public func available(_ signal: Signal) -> Int { directions[signal]?.values.reduce(0, +) ?? 0 }
    }

    /// The Monday on or before this day.
    public static func monday(_ day: LocalDay) -> LocalDay {
        // Day 0, 1 January 1970, was a Thursday.
        let sinceMonday = ((day.number + 3) % 7 + 7) % 7
        return day.advanced(by: -sinceMonday)
    }

    /// Finished weeks that have a note or a night, the newest first. A week is finished once Monday has come where the user is.
    public static func weeks(_ book: MoodBook, _ trends: Trends?, today: LocalDay) -> [ClosedRange<LocalDay>] {
        let end = monday(today)
        var found = Set(book.notes.map { monday($0.day) })
        if let all = trends?.assessments {
            for number in all.baselines.days.lowerBound.number...all.baselines.days.upperBound.number where all.hasNight(LocalDay(number: number)) {
                found.insert(monday(LocalDay(number: number)))
            }
        }
        return found.filter { $0 < end }.sorted(by: >).map { $0...$0.advanced(by: 6) }
    }

    /// `week` begins on a Monday. A note belongs to the day it had where it was made, and a night to the day of waking up.
    public init(_ week: ClosedRange<LocalDay>, _ book: MoodBook, _ trends: Trends?) {
        days = week
        let notes = book.notes.filter { week.contains($0.day) }
        var noted = Noted(notes: notes.count, days: Set(notes.map(\.day)).count)
        for word in MoodWord.allCases {
            let count = Set(notes.filter { $0.word == word }.map(\.day)).count
            if count > 0 { noted.words[word] = count }
        }
        for label in Set(notes.flatMap(\.labels)) { noted.labels[label] = Set(notes.filter { $0.labels.contains(label) }.map(\.day)).count }
        self.noted = noted

        guard let all = trends?.assessments, all.baselines.days.overlaps(week) else { measured = nil; return }
        var measured = Measured()
        for number in week.lowerBound.number...week.upperBound.number {
            guard let night = OvernightRecovery(all, LocalDay(number: number)) else { measured.notCalculated += 1; continue }
            guard night.state != .notEnoughData else {
                measured.without += 1
                for cause in all.hasNight(night.day) ? night.causes : [.noSleep] { measured.causes[cause, default: 0] += 1 }
                continue
            }
            measured.nights += 1
            measured.states[night.state, default: 0] += 1
            for finding in night.findings { if let d = finding.direction { measured.directions[finding.signal, default: [:]][d, default: 0] += 1 } }
        }
        self.measured = measured
    }
}
