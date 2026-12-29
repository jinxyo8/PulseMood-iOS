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
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var folder = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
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
