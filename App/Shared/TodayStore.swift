import Foundation
import PulseMoodCore

/// The last result, protected like the report. The iPhone and the Watch each have their own.
struct TodayStore: TodayFile {
    private let file = PrivateFile(folder: .applicationSupportDirectory.appending(path: "Today", directoryHint: .isDirectory), name: "result.json")

    func load() throws -> Data? { try file.load() }
    func save(_ data: Data) throws { try file.save(data) }
    func delete() throws { try file.remove() }
}
