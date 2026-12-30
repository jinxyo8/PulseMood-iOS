import Foundation
@testable import PulseMoodCore
import Testing

@MainActor @Suite struct MoodNotesTests {
    private final class File: MoodFile {
        var data: Data?
        var isLocked = false
        var fails = false
        var saves = 0
        func load() throws -> Data? { if isLocked { throw CocoaError(.fileReadNoPermission) }; return data }
        func save(_ data: Data) throws { if fails || isLocked { throw CocoaError(.fileWriteNoPermission) }; saves += 1; self.data = data }
        func delete() throws { if fails { throw CocoaError(.fileWriteUnknown) }; data = nil }
    }
    private let la = TimeZone(identifier: "America/Los_Angeles")!, now = at("2026-06-10 12:00", "America/Los_Angeles")
    private func note(_ word: MoodWord = .calm, _ time: String = "2026-06-10 09:00", text: String = "", labels: [MoodLabel] = []) -> MoodNote {
        MoodNote(word, labels: labels, text: text, at: at(time, la.identifier), in: la, now: now)
    }
    private func keeper(_ file: File = File()) -> MoodKeeper { let k = MoodKeeper(file); k.open(); return k }

    // MARK: One note

    @Test func keepsTimeAndPlace() throws {
        var n = note(.wired, "2026-06-09 23:30")
        #expect(n.day.description == "2026-06-09" && n.timeZoneId == la.identifier && n.createdAt == now && n.isAddedLater)
        #expect(!note(.calm, "2026-06-10 11:30").isAddedLater)
        // Looked at and changed in Tokyo, it still belongs to the evening in Los Angeles.
        n.set(time: at("2026-06-09 23:45", la.identifier), now: now)
        #expect(n.day.description == "2026-06-09")
        n.set(time: now.addingTimeInterval(86_400), now: now)
        #expect(n.time == now && n.day.description == "2026-06-10")
        #expect(note(.calm, "2026-06-11 09:00").time == now, "Never in the future")
        // Where the clock jumps, and where an hour comes twice.
        for time in ["2026-03-08 03:30", "2026-11-01 01:30", "2026-11-01 23:59"] { #expect(note(.calm, time).day.description == String(time.prefix(10)) || at(time, la.identifier) > now) }
    }

    @Test func textAndLabels() throws {
        let own = try #require(MoodLabel(own: "  long   run \n"))
        #expect(own.own == "long run" && MoodLabel(own: " \n ") == nil && MoodLabel(own: String(repeating: "x", count: 99))?.own?.count == 30)
        let n = note(text: "\n " + String(repeating: "长", count: 600), labels: [.init(.work), own, .init(.work)])
        #expect(n.text.count == MoodNote.longestText && n.labels == [.init(.work), own])
        #expect(MoodLabel.offered.count == 7)
    }

    // MARK: Keeping them

    @Test func severalADayNewestFirst() throws {
        let file = File(), k = keeper(file)
        let a = note(.calm, "2026-06-10 08:00"), b = note(.anxious, "2026-06-10 10:00"), c = note(.drained, "2026-06-08 10:00")
        for n in [a, b, c] { try k.add(n) }
        #expect(k.book.notes.map(\.id) == [b.id, a.id, c.id])
        var changed = a
        (changed.word) = .focused
        changed.set(time: at("2026-06-10 11:00", la.identifier), now: now)
        try k.change(changed)
        #expect(k.book.notes.map(\.word) == [.focused, .anxious, .drained])
        try k.remove(b.id)
        let again = keeper(file)
        #expect(again.book == k.book && again.book.notes.map(\.id) == [a.id, c.id])
    }

    /// A deleted note doesn't come back from a page that still shows it.
    @Test func aDeletedNoteStaysDeleted() throws {
        let k = keeper(), n = note()
        try k.add(n)
        try k.remove(n.id)
        #expect(throws: MoodKeeper.Problem.deletedMeanwhile) { try k.change(n) }
        k.close()
        #expect(throws: MoodKeeper.Problem.notOpen) { try k.add(n) }
        #expect(throws: MoodKeeper.Problem.notOpen) { try k.change(n) }
        #expect(k.book.notes.isEmpty)
    }

    @Test func onScreenOnlyOnceItIsOnDisk() throws {
        let file = File(), k = keeper(file), n = note()
        try k.add(n)
        file.fails = true
        #expect(throws: CocoaError.self) { try k.add(note(.wired)) }
        #expect(throws: CocoaError.self) { try k.remove(n.id) }
        #expect(throws: CocoaError.self) { try k.deleteAll() }
        #expect(k.book.notes == [n])
    }

    /// What can't be read is never replaced.
    @Test func lockedOrNewer() throws {
        let file = File()
        try keeper(file).add(note())
        let before = file.data
        file.isLocked = true
        let k = keeper(file)
        #expect(k.state == .unreadable && k.hasSomething)
        #expect(throws: MoodKeeper.Problem.notOpen) { try k.add(note(.wired)) }
        file.isLocked = false
        k.open()
        #expect(k.state == .open && k.book.notes.count == 1 && file.data == before)

        file.data = Data(#"{"schema":2,"notes":"?"}"#.utf8)
        let newer = keeper(file)
        #expect(newer.state == .newer && newer.hasSomething)
        #expect(throws: MoodKeeper.Problem.notOpen) { try newer.add(note()) }
        try newer.deleteAll()
        #expect(file.data == nil && newer.state == .open && !newer.hasSomething)
        file.data = Data("broken".utf8)
        #expect(keeper(file).state == .unreadable)
    }

    @Test func ownLabels() throws {
        let file = File(), k = keeper(file), own = try #require(MoodLabel(own: "Garden"))
        try k.setLabels([.init(.work), own, own])
        try k.add(note(labels: [own]))
        try k.setLabels([.init(.work)])
        #expect(k.book.labels == [.init(.work)] && k.book.notes[0].labels == [own], "Older notes keep it")
        try k.deleteAll()
        #expect(k.book == MoodBook() && file.data == nil)
    }
}
