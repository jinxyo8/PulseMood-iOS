import Foundation
import PulseMoodCore

/// The last result, protected like the report. The iPhone and the Watch each have their own.
struct TodayStore: TodayFile {
    private let file: PrivateFile

    init() { file = PrivateFile(folder: .applicationSupportDirectory.appending(path: "Today", directoryHint: .isDirectory), name: "result.json") }
    /// On the Watch, the place of the last message among all others. It says nothing about the user, and a message
    /// can arrive while the Watch is locked.
    init(placeOfLastMessage: Void) {
        file = PrivateFile(folder: .applicationSupportDirectory.appending(path: "Order", directoryHint: .isDirectory), name: "last.json", isAlwaysReadable: true)
    }
    /// On the Watch, whether a change of the watch face was begun and not finished. It says nothing about the user either.
    init(markOfWatchFace: Void) {
        file = PrivateFile(folder: .applicationSupportDirectory.appending(path: "Order", directoryHint: .isDirectory), name: "face.txt", isAlwaysReadable: true)
    }

    func load() throws -> Data? { try file.load() }
    func save(_ data: Data) throws { try file.save(data) }
    func delete() throws { try file.remove() }
}
