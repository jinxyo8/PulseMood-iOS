import Foundation
import PulseMoodCore

/// Where the saved report is. The app uses a protected file.
public protocol ReportFile: Sendable {
    func load() throws -> SavedAudit?
    func save(_ audit: SavedAudit) throws
    func deleteAll() throws

    /// A mark on disk: the user asked to delete everything, and it isn't finished.
    var isDeleting: Bool { get }
    func markDeleting(_ on: Bool) throws
}

/// Keeps readings deleted in Health out of the saved report. The two are stored apart, so the record
/// holds the list of what is still to remove until the report has been written without it.
/// Also deletes both, and gives out no report until that is finished.
public struct ReportCleaner: Sendable {
    public struct StillDeleting: Error {}

    let file: any ReportFile
    let records: RecordStore

    public init(file: any ReportFile, records: RecordStore) {
        self.file = file
        self.records = records
    }

    /// The only way to open the saved report. Throws, instead of giving out a report that may still
    /// hold deleted readings. Nil means that there is none. Finishes a deletion that was interrupted.
    public func open() async throws -> SavedAudit? {
        try await finishDeleting()
        return try await clean(file.load())
    }

    /// Runs after every update of the record, also without a report on screen.
    public func clean(_ report: SavedAudit?) async throws -> SavedAudit? {
        let deleted = try await records.pendingRemovals()
        // Asked after the wait, so that nothing is written back once a deletion has begun.
        guard !file.isDeleting else { throw StillDeleting() }
        var report = report
        if report?.remove(deleted) == true, let cleaned = report {
            if cleaned.snapshot.isEmpty {
                try file.deleteAll()
                report = nil
            } else {
                try file.save(cleaned)
            }
        }
        try await records.finishRemovals(deleted)
        return report
    }

    /// Call `finishDeleting` afterwards. If that fails or the app stops, the mark stays and it can be tried again.
    public func startDeleting() throws { try file.markDeleting(true) }

    /// Deletes the record and the report. Does nothing if no deletion was started.
    public func finishDeleting() async throws {
        guard file.isDeleting else { return }
        var problem: (any Error)?
        do { try await records.deleteAll() } catch { problem = error }
        // One failing is no reason to keep the other.
        do { try file.deleteAll() } catch { problem = problem ?? error }
        if let problem { throw problem }
        try file.markDeleting(false)
    }
}
