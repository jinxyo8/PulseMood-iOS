import Foundation
import PulseMoodCore
import PulseMoodStore

/// The saved audit on disk: encrypted while the phone is locked, never backed up.
struct LocalStore: ReportFile {
    private var folder: URL { URL.applicationSupportDirectory.appending(path: "Audit", directoryHint: .isDirectory) }
    private var file: URL { folder.appending(path: "current.snapshot.json") }

    func save(_ audit: SavedAudit) throws {
        #if DEBUG && targetEnvironment(simulator)
        if UserDefaults.standard.bool(forKey: "failSaves") { throw CocoaError(.fileWriteUnknown) }
        #endif
        try folder.createWithoutBackup()
        try audit.encoded().write(to: file, options: [.atomic, .completeFileProtection])
    }

    func load() throws -> SavedAudit? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let written = try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
        return try SavedAudit.decode(Data(contentsOf: file), fileDate: written ?? .now)
    }

    func deleteAll() throws {
        #if DEBUG && targetEnvironment(simulator)
        if UserDefaults.standard.bool(forKey: "failDeletes") { throw CocoaError(.fileWriteUnknown) }
        #endif
        // The saved result too: it comes from the same data, and "everything" isn't done before both are gone.
        try TodayStore().delete()
        // The user's own notes only with everything else. This also runs when the report alone has become empty.
        if isDeleting { try MoodStore.remove() }
        if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
    }

    /// An empty file that says the user asked to delete everything. If the app stops halfway, the next
    /// launch finishes the job before opening anything.
    private var deletionMark: URL { URL.applicationSupportDirectory.appending(path: "deleting") }

    var isDeleting: Bool { FileManager.default.fileExists(atPath: deletionMark.path) }

    func markDeleting(_ on: Bool) throws {
        if on {
            try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try Data().write(to: deletionMark)
        } else if isDeleting {
            try FileManager.default.removeItem(at: deletionMark)
        }
    }
}

/// The last result of Today, protected like the report.
struct TodayStore: TodayFile {
    private var folder: URL { URL.applicationSupportDirectory.appending(path: "Today", directoryHint: .isDirectory) }
    private var file: URL { folder.appending(path: "result.json") }

    func load() throws -> Data? { FileManager.default.fileExists(atPath: file.path) ? try Data(contentsOf: file) : nil }

    func save(_ data: Data) throws {
        try folder.createWithoutBackup()
        try data.write(to: file, options: [.atomic, .completeFileProtection])
    }

    func delete() throws {
        if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
    }
}

/// The mood notes, in a folder of their own and protected like the report.
struct MoodStore: MoodFile {
    private var folder: URL { URL.applicationSupportDirectory.appending(path: "Mood", directoryHint: .isDirectory) }
    private var file: URL { folder.appending(path: "notes.json") }

    func load() throws -> Data? { FileManager.default.fileExists(atPath: file.path) ? try Data(contentsOf: file) : nil }

    func save(_ data: Data) throws {
        try folder.createWithoutBackup()
        try data.write(to: file, options: [.atomic, .completeFileProtection])
    }

    func delete() throws { try Self.remove() }

    /// Also part of "Delete saved data", which doesn't run on the main thread.
    nonisolated static func remove() throws {
        let folder = URL.applicationSupportDirectory.appending(path: "Mood", directoryHint: .isDirectory)
        if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
    }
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

private extension URL {
    func createWithoutBackup() throws {
        try FileManager.default.createDirectory(at: self, withIntermediateDirectories: true)
        var folder = self
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }
}

/// Small settings that say nothing about health.
extension UserDefaults {
    func decoded<T: Decodable>(_ key: String) -> T? { data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
    func encode<T: Encodable>(_ value: T, _ key: String) { set(try? JSONEncoder().encode(value), forKey: key) }
}
