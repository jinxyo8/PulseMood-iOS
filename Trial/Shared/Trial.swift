import Foundation
import Security

/// In the language of the device.
func t(_ en: String, _ zh: String) -> String { Locale.preferredLanguages.first?.hasPrefix("zh") == true ? zh : en }

/// What the iPhone sends. Always made up: nothing here comes from Health.
struct Snapshot: Codable, Hashable, Sendable {
    enum Way: String, Codable, Sendable {
        /// Replaces the one still waiting.
        case context
        /// Asks for the watch face at once, a limited number of times a day.
        case face
    }
    var number: Int
    /// Nil deletes what is there.
    var word: String?
    var way: Way
    var sentAt: Date
    /// The watch face must stop showing it by itself then.
    var expiresAt: Date

    static let words = ["more", "usual", "less"]

    var title: String {
        switch word {
        case "more": t("More than usual", "恢复高于平时")
        case "usual": t("About usual", "与平时相近")
        case "less": t("Less than usual", "恢复低于平时")
        default: t("Nothing here", "没有内容")
        }
    }
    var symbol: String {
        switch word { case "more": "sun.max.fill"; case "usual": "circle.fill"; case "less": "moon.fill"; default: "circle.dotted" }
    }
}

/// Sent back by the Watch, with the time it arrived there.
struct Answer: Codable, Hashable, Sendable, Identifiable {
    var number: Int
    var way: Snapshot.Way
    var isDeletion: Bool
    var sentAt: Date
    var arrivedAt: Date
    /// Whether the Watch app was open.
    var wasOpen: Bool
    /// Older than what was there, so it was turned down.
    var wasRefused: Bool
    var id: String { "\(number)-\(way.rawValue)-\(arrivedAt.timeIntervalSince1970)" }
    var seconds: Double { arrivedAt.timeIntervalSince(sentAt) }
}

/// The watch face asked what to show. That isn't yet the moment it is seen.
struct FaceRequest: Codable, Hashable, Sendable {
    /// Of the result it was given. Nil: the plain shape.
    var number: Int?
    var at: Date
}

/// Shared by the Watch app and its watch face through the Watch's keychain. A free Apple account can't sign an App Group.
/// Both name the same keychain group first, so it is used without being named here.
enum Shared {
    /// Whether this build may use the keychain at all. That the watch face reads it shows only when it asks.
    static var isAllowed: Bool { SecItemCopyMatching(item("snapshot") as CFDictionary, nil) != errSecMissingEntitlement }

    private static func item(_ key: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "PulseMoodTrial", kSecAttrAccount: key, kSecUseDataProtectionKeychain: true]
    }
    private static func read<T: Decodable>(_ key: String) -> T? {
        var result: CFTypeRef?
        guard SecItemCopyMatching(item(key).merging([kSecReturnData: true]) { $1 } as CFDictionary, &result) == errSecSuccess else { return nil }
        return (result as? Data).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
    private static func write<T: Encodable>(_ value: T?, _ key: String) {
        guard let value, let data = try? JSONEncoder().encode(value) else { SecItemDelete(item(key) as CFDictionary); return }
        // Never leaves this Watch, and the watch face can also read it while the Watch is locked.
        let content: [CFString: Any] = [kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        if SecItemUpdate(item(key) as CFDictionary, content as CFDictionary) == errSecItemNotFound {
            SecItemAdd(item(key).merging(content) { $1 } as CFDictionary, nil)
        }
    }

    /// Also a deletion, which keeps older results out.
    static var snapshot: Snapshot? {
        get { read("snapshot") }
        set { write(newValue, "snapshot") }
    }
    /// Newest first.
    static var faceRequests: [FaceRequest] {
        get { read("faceRequests") ?? [] }
        set { write(Array(newValue.prefix(30)), "faceRequests") }
    }
}

extension Date {
    var clock: String { formatted(date: .omitted, time: .standard) }
}
