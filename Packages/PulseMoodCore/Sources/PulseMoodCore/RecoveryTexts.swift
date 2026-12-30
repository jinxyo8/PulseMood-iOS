import Foundation

/// The words for overnight recovery. Neutral: no good or bad, no diagnosis, no cause.
public struct RecoveryTexts: Sendable {
    public let language: ReportLanguage

    public init(_ language: ReportLanguage) { self.language = language }

    private func t(_ en: String, _ zh: String) -> String { language == .chinese ? zh : en }

    public func title(_ s: OvernightRecovery.State) -> String {
        switch s {
        case .more: t("More than usual", "恢复高于平时")
        case .usual: t("About usual", "与平时相近")
        case .less: t("Less than usual", "恢复低于平时")
        case .oneSignal: t("One signal changed", "单项变化")
        case .disagree: t("Signals disagree", "信号不一致")
        case .notEnoughData: t("Not enough data", "数据不足")
        }
    }

    // MARK: Counting past nights

    public func limit(_ x: Double) -> String { x == 1 ? "1.0" : Format.number(x, 2).replacing(/0$/, with: "") }

    /// "24 (31%)"
    public func share(_ part: Int, of all: Int) -> String { all == 0 ? "\(part)" : "\(part) (\(percent(part, of: all)))" }

    /// A dash without anything to divide by.
    public func percent(_ part: Int, of all: Int) -> String { all == 0 ? "–" : "\(Int((100 * Double(part) / Double(all)).rounded()))%" }

    public func nights(_ n: Int) -> String { t(n == 1 ? "1 night" : "\(n) nights", "\(n) 晚") }

    public func cause(_ c: RecoveryCalibration.Cause) -> String {
        switch c {
        case .noSleep: t("No main sleep was found", "没有找到主要睡眠")
        case .missingReadings: t("HRV or heart rate is missing", "缺少 HRV 或心率")
        case .shortHistory: t("Fewer than 14 nights to compare with", "可比较的夜晚不足 14 晚")
        case .similarNights: t("The last 30 nights hardly differ", "最近 30 晚几乎没有差异")
        case .quality: t("Too few readings, or incomplete ones", "读数过少或不完整")
        case .comparison: t("Too much of the last 30 nights is gone", "最近 30 晚的数据缺失过多")
        case .watchChange: t("Too few nights with this watch", "使用这块手表的夜晚过少")
        }
    }

    public func evidence(_ e: RecoveryCalibration.Evidence) -> String {
        switch e {
        case .tooLittle: t("Fewer than 30 nights have a result. That is too few to choose a limit.", "有结果的夜晚不足 30 晚，不足以选择阈值。")
        case .exploratory: t("30 to 59 nights have a result. Enough for a first look, not to choose a limit.", "有结果的夜晚为 30 至 59 晚，可以初步了解，但不足以选择阈值。")
        case .usable: t("60 to 89 nights have a result. Enough for a first choice.", "有结果的夜晚为 60 至 89 晚，足以作出初步选择。")
        case .good: t("90 or more nights have a result. Enough to choose a limit.", "有结果的夜晚达到 90 晚，足以选择阈值。")
        }
    }

    public func move(_ m: RecoveryCalibration.Move) -> String { t("\(title(m.from)) → \(title(m.to))", "\(title(m.from)) → \(title(m.to))") }
}
