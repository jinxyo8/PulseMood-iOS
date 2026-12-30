import Foundation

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
    var id: String { "\(number)-\(way.rawValue)" }
    var seconds: Double { arrivedAt.timeIntervalSince(sentAt) }
}

/// Shared by the Watch app and its watch face, if the Apple account allows that.
enum Shared {
    static let group = "group.io.github.jinxyo8.PulseMoodTrial"
    static var isAllowed: Bool { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil }
    private static var store: UserDefaults? { isAllowed ? UserDefaults(suiteName: group) : nil }

    static var snapshot: Snapshot? {
        get { store?.data(forKey: "snapshot").flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) } }
        set { store?.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "snapshot") }
    }
    /// When the watch face last asked what to show.
    static var faceAskedAt: Date? {
        get { store?.object(forKey: "faceAskedAt") as? Date }
        set { store?.set(newValue, forKey: "faceAskedAt") }
    }
}

extension Date {
    var clock: String { formatted(date: .omitted, time: .standard) }
}
