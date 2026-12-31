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

    /// For the smallest places on a watch face. With limited data it becomes a question. VoiceOver reads the whole title.
    public func small(_ s: OvernightRecovery.State, isLimited: Bool = false) -> String {
        if isLimited { return small(s) + t("?", "？") }
        return switch s {
        case .more: t("More", "较高")
        case .usual: t("Usual", "相近")
        case .less: t("Less", "较低")
        case .oneSignal: t("1 signal", "单项")
        case .disagree: t("Mixed", "不一致")
        case .notEnoughData: t("Low data", "数据少")
        }
    }

    /// For one line on a watch face.
    public func line(_ s: OvernightRecovery.State, isLimited: Bool) -> String { isLimited ? small(s) + t(" · limited data", " · 依据有限") : title(s) }

    public func meaning(_ s: OvernightRecovery.State) -> String {
        switch s {
        case .more: t("HRV and sleeping heart rate both point to more recovery than usual.", "HRV 和睡眠心率都显示恢复高于平时。")
        case .usual: t("Your overnight measurements show no clear overall change in recovery.", "夜间测量结果没有显示恢复有明显的整体变化。")
        case .less: t("At least two signals point to less recovery than usual, and none to more.", "至少两个信号显示恢复低于平时，没有信号显示高于平时。")
        case .oneSignal: t("One signal points to a change in recovery.", "有一个信号显示恢复发生变化。")
        case .disagree: t("Some signals point to more recovery than usual, others to less.", "有的信号显示恢复高于平时，有的显示低于平时。")
        case .notEnoughData: t("HRV or heart rate of this night can't be compared.", "这一晚的 HRV 或心率无法比较。")
        }
    }

    /// Nil: the signal can't be used.
    public func direction(_ d: OvernightRecovery.Direction?, _ s: Signal) -> String {
        switch d {
        case .clearlyHigher: s == .sleepDuration ? t("Longer than usual. Extra sleep alone doesn't determine recovery.", "长于平时。多睡本身不能决定恢复情况。") : t("Clearly higher than usual", "明显高于平时")
        case .clearlyLower: s == .sleepDuration ? t("Clearly shorter than usual", "明显短于平时") : t("Clearly lower than usual", "明显低于平时")
        case .similar: t("Close to usual", "与平时接近")
        case nil: t("Can't be used", "无法使用")
        }
    }

    /// For counting nights, without the note about longer sleep.
    public func short(_ d: OvernightRecovery.Direction, _ s: Signal) -> String {
        s == .sleepDuration && d == .clearlyHigher ? t("Longer than usual", "长于平时") : direction(d, s)
    }

    /// The night itself isn't named by a date while it is the last one.
    public func night(_ day: LocalDay, isLast: Bool, locale: Locale) -> String {
        let date = TrendTexts(language, locale: locale).shortDate(day)
        return isLast ? t("Last night", "昨晚") : t("Night to \(date)", "截至 \(date) 的一晚")
    }

    /// About the data, not about how someone really is.
    public var limitedData: String { t("Based on limited data", "数据依据有限") }
    public var noNewNight: String { t("No new night", "没有新的夜晚") }

    /// Always below the result.
    public var comparedWith: String {
        t("Compared with your own recent nights. This reflects overnight measurements and may differ from how you feel.",
          "与你近期的夜间数据相比。结果反映身体的夜间变化，可能与你的实际感受不同。")
    }

    public var nightsVary: String {
        t("Recovery varies from night to night. A single change may not mean much.", "每晚的恢复情况都会有波动，单晚变化未必有特别意义。")
    }

    // MARK: Counting past nights

    public func limit(_ x: Double) -> String { x == 1 ? "1.0" : Format.number(x, 2).replacing(/0$/, with: "") }

    /// "24 (31%)"
    public func share(_ part: Int, of all: Int) -> String { all == 0 ? "\(part)" : "\(part) (\(percent(part, of: all)))" }

    /// A dash without anything to divide by.
    public func percent(_ part: Int, of all: Int) -> String { all == 0 ? "–" : "\(Int((100 * Double(part) / Double(all)).rounded()))%" }

    public func nights(_ n: Int) -> String { t(n == 1 ? "1 night" : "\(n) nights", "\(n) 晚") }

    public func cause(_ c: OvernightRecovery.Cause) -> String {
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
