import Foundation
import Observation

/// Five words with no order and no score. None is better than another.
public enum MoodWord: String, CaseIterable, Codable, Sendable {
    case calm, focused, anxious, drained, wired
}

/// One of PulseMood's labels by its code, or one of the user's own by its text.
public struct MoodLabel: Codable, Hashable, Sendable {
    public enum Known: String, CaseIterable, Codable, Sendable {
        case work, exercise, caffeine, social, travel, discomfort, lateNight = "late_night"
    }

    public let known: Known?
    public let own: String?

    public init(_ known: Known) { (self.known, own) = (known, nil) }

    /// Nil when nothing is left of it. Short, because it has to fit on a button.
    public init?(own text: String) {
        let text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !text.isEmpty else { return nil }
        (known, own) = (nil, String(text.prefix(30)))
    }

    public static let offered = Known.allCases.map(MoodLabel.init)
}

/// What the user wrote down about themselves. It never changes a measured result, and no result changes it.
/// Rules: docs/algorithms/mood-notes.md.
public struct MoodNote: Codable, Hashable, Identifiable, Sendable {
    public static let longestText = 500

    public let id: UUID
    public var word: MoodWord
    /// In the order chosen, each once.
    public private(set) var labels: [MoodLabel]
    public private(set) var text: String
    /// When the user felt like this, by their own account.
    public private(set) var time: Date
    /// Where they were then. A later flight doesn't move the note to another day.
    public private(set) var timeZoneId: String
    public private(set) var day: LocalDay
    /// When it was written down, which can be later.
    public let createdAt: Date

    /// `time` is never in the future.
    public init(id: UUID = UUID(), _ word: MoodWord, labels: [MoodLabel] = [], text: String = "", at time: Date, in zone: TimeZone, now: Date) {
        (self.id, self.word, createdAt) = (id, word, now)
        (self.labels, self.text, self.time, timeZoneId) = ([], "", min(time, now), zone.identifier)
        day = LocalDay(self.time, in: zone)
        set(labels: labels)
        set(text: text)
    }

    public var zone: TimeZone { TimeZone(identifier: timeZoneId) ?? .gmt }
    /// Written down more than an hour afterwards.
    public var isAddedLater: Bool { createdAt.timeIntervalSince(time) > 3600 }

    public mutating func set(labels: [MoodLabel]) {
        var seen: Set<MoodLabel> = []
        self.labels = labels.filter { seen.insert($0).inserted }
    }

    public mutating func set(text: String) { self.text = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.longestText)) }

    /// By the clock of the place where the note was made.
    public mutating func set(time: Date, now: Date) {
        self.time = min(time, now)
        day = LocalDay(self.time, in: zone)
    }
}

/// Everything in the file of the notes.
public struct MoodBook: Codable, Hashable, Sendable {
    public static let schema = 1
    public private(set) var schema = Self.schema
    /// Newest first.
    public private(set) var notes: [MoodNote] = []
    /// What the user can choose from. Taking one away here leaves it on older notes.
    public var labels = MoodLabel.offered

    public init() {}

    public mutating func put(_ note: MoodNote) {
        notes.removeAll { $0.id == note.id }
        notes.append(note)
        notes.sort { ($0.time, $0.createdAt, $0.id.uuidString) > ($1.time, $1.createdAt, $1.id.uuidString) }
    }

    public mutating func remove(_ id: UUID) { notes.removeAll { $0.id == id } }

    public struct Newer: Error {}

    public func encoded() throws -> Data { try JSONEncoder().encode(self) }

    /// Throws `Newer` for a file of a later version, which is never overwritten.
    public static func decode(_ data: Data) throws -> MoodBook {
        struct Version: Decodable { var schema: Int }
        guard try JSONDecoder().decode(Version.self, from: data).schema <= schema else { throw Newer() }
        return try JSONDecoder().decode(Self.self, from: data)
    }
}

/// The file of the notes, apart from everything about Health.
@MainActor public protocol MoodFile {
    /// Nil if there is none.
    func load() throws -> Data?
    func save(_ data: Data) throws
    func delete() throws
}

/// Keeps the notes. A change is on screen only once it is on disk.
@MainActor @Observable
public final class MoodKeeper {
    public enum State: Hashable, Sendable {
        /// Not opened yet, or everything is being deleted.
        case closed
        case open
        /// The file is there but can't be read now, for example because the iPhone is locked. Nothing is written then,
        /// because that would replace the notes in it.
        case unreadable
        /// From a later version of the app.
        case newer
    }

    public enum Problem: Error, Hashable, Sendable {
        case notOpen
        /// Changed on one page after it was deleted on another. It doesn't come back.
        case deletedMeanwhile
    }

    public private(set) var state = State.closed
    public private(set) var book = MoodBook()
    private let file: any MoodFile

    public init(_ file: any MoodFile) { self.file = file }

    /// Whether anything is kept, also when it can't be read.
    public var hasSomething: Bool { state == .unreadable || state == .newer || book != MoodBook() }

    public func open() {
        guard state != .open else { return }
        do {
            book = try file.load().map(MoodBook.decode) ?? MoodBook()
            state = .open
        } catch { state = error is MoodBook.Newer ? .newer : .unreadable }
    }

    /// Before everything is deleted. Nothing can be written until it is opened again.
    public func close() { (state, book) = (.closed, MoodBook()) }

    public func add(_ note: MoodNote) throws { try change { $0.put(note) } }

    public func change(_ note: MoodNote) throws {
        guard book.notes.contains(where: { $0.id == note.id }) else { throw state == .open ? Problem.deletedMeanwhile : .notOpen }
        try change { $0.put(note) }
    }

    public func remove(_ id: UUID) throws { try change { $0.remove(id) } }

    public func setLabels(_ labels: [MoodLabel]) throws {
        var seen: Set<MoodLabel> = []
        try change { $0.labels = labels.filter { seen.insert($0).inserted } }
    }

    /// All notes and the user's own labels. Also when the file can't be read.
    public func deleteAll() throws {
        guard state != .closed else { throw Problem.notOpen }
        try file.delete()
        (state, book) = (.open, MoodBook())
    }

    private func change(_ work: (inout MoodBook) -> Void) throws {
        guard state == .open else { throw Problem.notOpen }
        var new = book
        work(&new)
        guard new != book else { return }
        try file.save(new.encoded())
        book = new
    }
}
