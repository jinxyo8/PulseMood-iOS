import Foundation
import PulseMoodCore

/// Where the saved report is. The app uses a protected file.
public protocol ReportFile: Sendable {
    func load() throws -> SavedAudit?
    func save(_ audit: SavedAudit) throws
    func deleteAll() throws
}

/// Keeps readings deleted in Health out of the saved report. The two are stored apart, so the record
/// holds the list of what is still to remove until the report has been written without it.
public struct ReportCleaner: Sendable {
    let file: any ReportFile
    let records: RecordStore

    public init(file: any ReportFile, records: RecordStore) {
        self.file = file
        self.records = records
    }

    /// The only way to open the saved report. Throws, instead of giving out a report that may still
    /// hold deleted readings. Nil means that there is none.
    public func open() async throws -> SavedAudit? { try await clean(file.load()) }

    /// Runs after every update of the record, also without a report on screen.
    public func clean(_ report: SavedAudit?) async throws -> SavedAudit? {
        let deleted = try await records.pendingRemovals()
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
}
