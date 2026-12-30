import Foundation
import PulseMoodCore
import PulseMoodStore

/// The saved audit on disk: encrypted while the phone is locked, never backed up.
struct LocalStore: ReportFile {
    private let file = PrivateFile(folder: .applicationSupportDirectory.appending(path: "Audit", directoryHint: .isDirectory), name: "current.snapshot.json")

    func save(_ audit: SavedAudit) throws {
        #if DEBUG && targetEnvironment(simulator)
        if UserDefaults.standard.bool(forKey: "failSaves") { throw CocoaError(.fileWriteUnknown) }
        #endif
        try file.save(audit.encoded())
    }

    func load() throws -> SavedAudit? {
        guard let data = try file.load() else { return nil }
        let written = try FileManager.default.attributesOfItem(atPath: file.url.path)[.modificationDate] as? Date
        return try SavedAudit.decode(data, fileDate: written ?? .now)
    }

    func deleteAll() throws {
        #if DEBUG && targetEnvironment(simulator)
        if UserDefaults.standard.bool(forKey: "failDeletes") { throw CocoaError(.fileWriteUnknown) }
        #endif
        // The saved result too: it comes from the same data, and "everything" isn't done before both are gone.
        try TodayStore().delete()
        // The user's own notes only with everything else. This also runs when the report alone has become empty.
        if isDeleting { try MoodStore.file.remove() }
        try file.remove()
    }

    /// An empty file that says the user asked to delete everything. If the app stops halfway, the next
    /// launch finishes the job before opening anything.
    private var deletionMark: URL { URL.applicationSupportDirectory.appending(path: "deleting") }

    /// If it can't be told, the answer is yes: then nothing is opened, instead of showing what should be gone.
    var isDeleting: Bool {
        do { _ = try Data(contentsOf: deletionMark); return true } catch { return !PrivateFile.saysMissing(error) }
    }

    func markDeleting(_ on: Bool) throws {
        if on {
            try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try Data().write(to: deletionMark)
        } else {
            do { try FileManager.default.removeItem(at: deletionMark) } catch where PrivateFile.saysMissing(error) {}
        }
    }
}

/// The last result of Today, protected like the report.
struct TodayStore: TodayFile {
    private let file = PrivateFile(folder: .applicationSupportDirectory.appending(path: "Today", directoryHint: .isDirectory), name: "result.json")

    func load() throws -> Data? { try file.load() }
    func save(_ data: Data) throws { try file.save(data) }
    func delete() throws { try file.remove() }
}

/// The mood notes, in a folder of their own and protected like the report.
struct MoodStore: MoodFile {
    nonisolated static let file = PrivateFile(folder: .applicationSupportDirectory.appending(path: "Mood", directoryHint: .isDirectory), name: "notes.json")

    func load() throws -> Data? { try Self.file.load() }
    func save(_ data: Data) throws { try Self.file.save(data) }
    func delete() throws { try Self.file.remove() }
}

#if DEBUG && targetEnvironment(simulator)
/// `-sampleNotes YES`: made-up notes for the pictures and the button tests. Never on disk.
final class SampleNotes: MoodFile {
    private var data: Data?
    init() {
        var book = MoodBook()
        let zone = TimeZone.current, labels = MoodLabel.offered
        for (i, word) in [MoodWord.calm, .drained, .focused, .anxious, .calm, .wired, .calm, .focused, .drained, .calm, .anxious, .calm].enumerated() {
            let time = Date.now.addingTimeInterval(Double(-i) * 86_400 * 1.3 - 5400)
            book.put(MoodNote(word, labels: i % 3 == 0 ? [labels[i % 7]] : [], text: i == 1 ? "示例" : "", at: time, in: zone, now: time.addingTimeInterval(60)))
        }
        data = try? book.encoded()
    }
    func load() throws -> Data? { data }
    func save(_ data: Data) throws { self.data = data }
    func delete() throws { data = nil }
}
#endif

/// Small settings that say nothing about health.
extension UserDefaults {
    func decoded<T: Decodable>(_ key: String) -> T? { data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
    func encode<T: Encodable>(_ value: T, _ key: String) { set(try? JSONEncoder().encode(value), forKey: key) }
}
