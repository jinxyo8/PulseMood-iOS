import Foundation

/// One small file in a folder of its own: encrypted while the device is locked, and left out of backups.
/// It never asks whether the file exists: the answer is also "no" when that can't be found out, and then
/// something that is only out of reach would be replaced, or count as deleted.
public struct PrivateFile: Hashable, Sendable {
    public let folder: URL
    public let name: String
    /// Only for what says nothing about the user and is needed while the device is locked.
    public let isAlwaysReadable: Bool

    public init(folder: URL, name: String, isAlwaysReadable: Bool = false) { (self.folder, self.name, self.isAlwaysReadable) = (folder, name, isAlwaysReadable) }

    public var url: URL { folder.appendingPathComponent(name) }

    /// Nil only if there certainly is none. Everything else that goes wrong is thrown.
    public func load() throws -> Data? {
        do { return try Data(contentsOf: url) } catch where Self.saysMissing(error) { return nil }
    }

    public func save(_ data: Data) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #if os(Linux)
        try data.write(to: url, options: .atomic)
        #else
        var folder = folder, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        try data.write(to: url, options: [.atomic, isAlwaysReadable ? .noFileProtection : .completeFileProtection])
        #endif
    }

    /// The whole folder. Returns only once it is gone, or certainly never was there.
    public func remove() throws {
        do { try FileManager.default.removeItem(at: folder) } catch where Self.saysMissing(error) {}
    }

    /// Only what is certainly not there. Out of reach is something else.
    public static func saysMissing(_ error: any Error) -> Bool {
        let code = (error as? CocoaError)?.code
        return code == .fileNoSuchFile || code == .fileReadNoSuchFile
    }
}
