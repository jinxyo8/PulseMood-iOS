import Foundation

/// The words for mood notes, their export and the week. No word is better than another, and nothing says "because".
public struct MoodTexts: Sendable {
    public let language: ReportLanguage

    public init(_ language: ReportLanguage) { self.language = language }

    private func t(_ en: String, _ zh: String) -> String { language == .chinese ? zh : en }

    public func name(_ w: MoodWord) -> String {
        switch w {
        case .calm: t("Calm", "平静")
        case .focused: t("Focused", "专注")
        case .anxious: t("Anxious", "焦虑")
        case .drained: t("Drained", "疲惫")
        case .wired: t("Wired", "亢奋、难以放松")
        }
    }

    public func name(_ l: MoodLabel) -> String {
        switch l.known {
        case .work: t("Work", "工作")
        case .exercise: t("Exercise", "运动")
        case .caffeine: t("Caffeine", "咖啡因")
        case .social: t("Social", "社交")
        case .travel: t("Travel", "出行")
        case .discomfort: t("Physical discomfort", "身体不适")
        case .lateNight: t("Late night", "熬夜")
        case nil: l.own ?? ""
        }
    }

    public func days(_ n: Int) -> String { t(n == 1 ? "1 day" : "\(n) days", "\(n) 天") }

    /// Below both parts of a week.
    public var noLink: String {
        t("These are shown next to each other. PulseMood doesn't know whether one has to do with the other.",
          "两部分只是并排显示。PulseMood 不知道它们之间是否有关系。")
    }

    // MARK: The export

    fileprivate var columns: [String] {
        [t("Date", "日期"), t("Time", "时间"), t("Time zone", "时区"), t("Mood", "心情"), t("Labels", "标签"), t("Added later", "事后补记")]
    }
    fileprivate var textColumn: String { t("Text", "文字") }
    fileprivate var ownLabel: String { t("(own label)", "（自定义标签）") }
    fileprivate var yes: String { t("yes", "是") }
    public var fileName: String { t("PulseMood mood notes", "PulseMood 心情记录") }
}

/// The notes as a table, exactly as the preview shows it. Made only when the user asks for it, and never a file on its own.
public struct MoodExport: Hashable, Sendable {
    public let header: [String]
    public let rows: [[String]]

    /// Without `ownWords`, the texts are left out and the user's own labels only say that there was one.
    public init(_ notes: [MoodNote], ownWords: Bool, _ language: ReportLanguage) {
        let words = MoodTexts(language)
        header = words.columns + (ownWords ? [words.textColumn] : [])
        rows = notes.map { note in
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = note.zone
            let time = calendar.dateComponents([.hour, .minute], from: note.time)
            func two(_ n: Int?) -> String { String(100 + (n ?? 0)).suffix(2).description }
            var labels: [String] = []
            for label in note.labels.map({ $0.known == nil && !ownWords ? words.ownLabel : words.name($0) }) where !labels.contains(label) { labels.append(label) }
            return [note.day.description, "\(two(time.hour)):\(two(time.minute))", note.timeZoneId, words.name(note.word),
                    labels.joined(separator: language == .chinese ? "；" : "; "), note.isAddedLater ? words.yes : ""] + (ownWords ? [note.text] : [])
        }
    }

    /// With a mark at the start, so that spreadsheets read Chinese correctly.
    public var csv: Data { Data(("\u{FEFF}" + ([header] + rows).map { $0.map(Self.field).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n").utf8) }

    /// A text that starts like a formula must stay a text when a spreadsheet opens it.
    private static func field(_ text: String) -> String {
        let safe = text.first.map { "=+-@\t\r".contains($0) } == true ? "'" + text : text
        return safe.contains(where: { ",\"\n\r\r\n".contains($0) }) ? "\"" + safe.replacing("\"", with: "\"\"") + "\"" : safe
    }
}
