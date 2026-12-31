import Foundation

/// The words of the Trends screen. Neutral: no good or bad, no diagnosis, no cause.
public struct TrendTexts: Sendable {
    public let language: ReportLanguage
    /// For dates only.
    private let locale: Locale

    public init(_ language: ReportLanguage, locale: Locale) { (self.language, self.locale) = (language, locale) }

    private func t(_ en: String, _ zh: String) -> String { language == .chinese ? zh : en }

    // MARK: Names and numbers

    public func name(_ s: Signal) -> String {
        switch s {
        case .overnightHRV: t("Overnight HRV", "夜间 HRV")
        case .sleepingHeartRate: t("Sleeping heart rate", "睡眠心率")
        case .restingHeartRate: t("Resting heart rate", "静息心率")
        case .sleepDuration: t("Sleep duration", "睡眠时长")
        case .sleepRegularity: t("Sleep regularity", "睡眠规律性")
        }
    }

    public func about(_ s: Signal) -> String {
        switch s {
        case .overnightHRV: t("The middle value of the HRV readings of a night, as SDNN.", "一晚 HRV 读数（SDNN）的中位数。")
        case .sleepingHeartRate: t("The middle value of your heart rate in core, deep and REM sleep.", "核心、深度和快速眼动睡眠期间心率的中位数。")
        case .restingHeartRate: t("Apple's own value for the day.", "Apple 给出的当天数值。")
        case .sleepDuration: t("Time asleep in the main sleep of the night, without naps.", "夜间主要睡眠中睡着的时间，不含小睡。")
        case .sleepRegularity: t("How far the middle of your sleep usually is from its usual time, over 14 nights. Fewer minutes mean a steadier time.",
                                 "最近 14 晚的睡眠中点通常偏离平常时间多少。分钟数越少，时间越固定。")
        }
    }

    public func value(_ x: Double, _ s: Signal, digits: Int = 0) -> String {
        let number = Format.number(x, digits)
        switch s {
        case .overnightHRV: return t("\(number) ms", "\(number) 毫秒")
        case .sleepingHeartRate, .restingHeartRate: return t("\(number) bpm", "\(number) 次/分")
        case .sleepRegularity: return t("\(number) min", "\(number) 分钟")
        case .sleepDuration:
            let all = Int(x.rounded())
            return t("\(all / 60) h \(all % 60) min", "\(all / 60) 小时 \(all % 60) 分钟")
        }
    }

    /// Beside a chart, where sleep is marked in whole hours.
    public func axis(_ x: Double, _ s: Signal) -> String {
        guard s == .sleepDuration, x.remainder(dividingBy: 60) == 0 else { return value(x, s) }
        return t("\(Int(x) / 60) h", "\(Int(x) / 60) 小时")
    }

    public func date(_ day: LocalDay) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale)
        style.timeZone = .gmt
        return Date(timeIntervalSince1970: Double(day.number) * 86_400).formatted(style)
    }

    public func level(_ l: ConfidenceTier) -> String {
        switch l {
        case .high: t("High", "高")
        case .medium: t("Medium", "中")
        case .low: t("Low", "低")
        case .unknown: t("Unknown", "未知")
        }
    }

    /// For the axis of a chart.
    public func shortDate(_ day: LocalDay) -> String {
        var style = Date.FormatStyle(locale: locale).day().month(.abbreviated)
        style.timeZone = .gmt
        return Date(timeIntervalSince1970: Double(day.number) * 86_400).formatted(style)
    }

    /// Models stay as Apple writes them. Other apps go by their identifier.
    public func device(_ key: String) -> String {
        let parts = key.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        return parts.count == 2 && parts[0].hasPrefix("com.apple.") && !parts[1].isEmpty ? parts[1] : parts[0]
    }

    // MARK: The state of the screen

    public var notice: String {
        t("Provisional. These rules haven't been checked against real data yet. This isn't medical advice.",
          "暂定结果。这些规则尚未用真实数据核对，也不是医疗建议。")
    }

    public func problem(_ p: TrendsKeeper.Problem) -> (title: String, text: String) {
        switch p {
        case .noRecord:
            (t("No on-device record", "没有设备上的记录"),
             t("PulseMood needs a record on this iPhone. In Data > Overview, tap the button that reads Health data and choose to keep a record.",
               "PulseMood 需要这台 iPhone 上的记录。请在“数据”>“概览”中点按读取健康数据的按钮，并选择保存记录。"))
        case .firstImportUnfinished:
            (t("The first import isn't finished", "首次导入尚未完成"),
             t("Results would be wrong while part of your history is missing. Keep PulseMood open until the record is up to date.",
               "历史还不完整时，结果会出错。请保持 PulseMood 打开，直到记录更新完成。"))
        case .failed:
            (t("The record couldn't be read", "无法读取记录"),
             t("Nothing was changed. Unlock the iPhone and open PulseMood again.", "没有任何改动。请解锁 iPhone 并重新打开 PulseMood。"))
        }
    }

    // MARK: How a day compares

    public func standing(_ s: Standing, _ day: Trends.Day) -> String {
        switch s {
        case .higher: t("Higher than usual", "高于个人近期水平")
        case .lower: t("Lower than usual", "低于个人近期水平")
        case .usual: t("Within your usual range", "处于个人近期范围内")
        case .notCompared: t("Regularity isn't ranked, because neighbouring values share most of their nights.", "规律性不做排名，因为相邻的值共用大部分夜晚。")
        case .notReliable:
            day.quality.level == .low
                ? t("No comparison in words, because the data quality of this value is low.", "由于该值的数据质量低，不用文字作比较。")
                : t("No comparison in words, because confidence is low.", "由于置信度低，不用文字作比较。")
        case .unavailable(let reasons):
            reasons.first { $0 != .noValue }.map { reason($0, day.baseline.month) } ?? noValue(day.baseline.observation)
        }
    }

    public func noValue(_ v: DailyValue) -> String { v.missing.map(reason) ?? t("No value for this day.", "当天没有数值。") }

    /// What stands beside a value: which day it belongs to.
    public func recency(_ r: Recency, _ x: Trends.Day) -> String {
        let s = x.baseline.signal, day = x.baseline.day, isDay = s == .restingHeartRate
        if s == .sleepRegularity {
            let used = x.baseline.observation.used
            return t("14 nights ending \(date(day)), \(used) of them used", "截至 \(date(day)) 的近 14 晚，其中使用 \(used) 晚")
        }
        return switch r {
        case .today: t("Last night", "昨晚")
        case .todayMayChange: t("Today. Apple may still revise it", "今天，Apple 之后可能会修正")
        case .latestNight: t("Latest night, \(date(day))", "最近一晚，\(date(day))")
        case .past: isDay ? t("From \(date(day)), not today", "\(date(day)) 的数值，不是今天的")
                          : t("From \(date(day)), not last night", "\(date(day)) 的数值，不是昨晚的")
        }
    }

    /// Why the newest value isn't from last night or today. Nil while that is still to be expected.
    public func missingNow(_ s: Signal, _ recency: Recency, today: Trends.Day?) -> String? {
        guard recency == .past, let today, today.value == nil else { return nil }
        return switch s {
        case .restingHeartRate: t("There is no value for today yet.", "今天还没有数值。")
        case .sleepRegularity: t("There is no newer value. \(noValue(today.baseline.observation))", "没有更新的数值。\(noValue(today.baseline.observation))")
        default: t("Last night: \(noValue(today.baseline.observation))", "昨晚：\(noValue(today.baseline.observation))")
        }
    }

    public func usual(_ b: Baseline) -> String {
        b.month.median.value.map { t("30-day median: \(value($0, b.signal))", "近 30 天中位数：\(value($0, b.signal))") }
            ?? reason(b.month.median.reasons[0], b.month)
    }

    /// "24 of 30 days"
    public func coverage(_ r: Baseline.Reference) -> String {
        let all = r.days.upperBound.number - r.days.lowerBound.number + 1
        return t("\(r.used) of \(all) days", "\(all) 天中的 \(r.used) 天")
    }

    public func maturity(_ m: Baseline.Maturity) -> String {
        let days = m.total == 1 ? "1 day" : "\(m.total) days"
        return t("\(m.tier.label). \(days) with a value before this one, \(m.recent) of them in the last 90.",
                 "\(m.tier.label)。此前共有 \(m.total) 天有数值，其中 \(m.recent) 天在最近 90 天内。")
    }

    // MARK: Gradual change

    /// The first sentence says what was found, the second may say that a device could explain it.
    public func change(_ c: GradualChange) -> [String] {
        // One more digit if both would look the same.
        let digits = c.signal != .sleepDuration && Format.number(c.recent, 0) == Format.number(c.earlier, 0) ? 1 : 0
        let recent = value(c.recent, c.signal, digits: digits), earlier = value(c.earlier, c.signal, digits: digits)
        let name = c.signal == .overnightHRV ? t("overnight HRV", "夜间 HRV") : t(self.name(c.signal).lowercased(), self.name(c.signal))
        return [t("In the 30 days ending \(date(c.day)), your median \(name) was \(recent), compared with \(earlier) in the preceding 60 days.",
                  "截至 \(date(c.day)) 的 30 天内，你的\(name)中位数为 \(recent)，之前 60 天为 \(earlier)。")]
            + (c.mayBeWatch ? [t("A change in recording device may have contributed.", "更换记录设备可能是原因之一。")] : [])
    }

    // MARK: Looking back

    public var rebuiltNote: String {
        t("Made from your Health data as it is today. Apple may have added, revised or removed values since.",
          "根据健康数据今天的内容得出。此后 Apple 可能增加、修正或移除过数值。")
    }

    public func knownNote(_ day: LocalDay, isToday: Bool) -> String {
        isToday ? t("Only what PulseMood had read by now.", "只使用 PulseMood 到现在为止已读取的内容。")
            : t("Only what PulseMood had read by the end of \(date(day)). Readings that arrived later are left out.",
                "只使用 PulseMood 在 \(date(day)) 结束前已读取的内容，之后收到的读数不计入。")
    }

    /// Only if the end of that day is a guess.
    public func uncertainEnd(_ end: DayEnd) -> String? {
        end.doubt.map {
            switch $0 {
            case .notRecorded:
                t("The record doesn't say which time zone this day was in. When it ended is a guess, by the clock of \(end.timeZoneId).",
                  "记录中没有说明这一天所在的时区。它的结束时间是按 \(end.timeZoneId) 时间推测的。")
            case .lost:
                t("Something that was deleted later or can't be read now may have been from another time zone. When this day ended is a guess, by the clock of \(end.timeZoneId), so the result may have been different.",
                  "后来被删除或现在无法读取的内容可能来自另一个时区。这一天的结束时间是按 \(end.timeZoneId) 时间推测的，因此当时的结果可能不同。")
            }
        }
    }

    public var notKnown: String {
        t("PulseMood had no complete record by the end of this day.", "到这一天结束时，PulseMood 还没有完整的记录。")
    }

    public var incomplete: String {
        t("Something this may depend on was deleted later or can't be read now, so it may have been different.",
          "它可能依赖的内容后来被删除，或现在无法读取，因此当时的结果可能不同。")
    }

    // MARK: Reasons

    public enum Subject: Sendable { case value, comparison }

    public func reason(_ r: AssessmentReason, _ day: Trends.Day, _ subject: Subject) -> String {
        switch r {
        case .missing(let m): reason(m)
        case .unavailable(.noValue): noValue(day.baseline.observation)
        case .unavailable(let b): reason(b, day.baseline.month)
        case .weakness(let w): reason(w, day, subject)
        }
    }

    public func reason(_ r: MissingReason) -> String {
        switch r {
        case .noSleep: t("No sleep was recorded.", "没有睡眠记录。")
        case .sleepTooShort: t("There was sleep, but less than 3 hours.", "有睡眠，但不足 3 小时。")
        case .sleepOutsideWindow: t("The sleep ended before 3:00 or after 15:00, so it doesn't count as a night.", "睡眠在 3:00 之前或 15:00 之后结束，因此不算作夜晚。")
        case .noSleepStages: t("The night has no core, deep or REM sleep, which this value needs.", "当晚没有核心、深度或快速眼动睡眠，而该值需要这些阶段。")
        case .noOvernightHRV: t("The night has no HRV reading that can be used.", "当晚没有可用的 HRV 读数。")
        case .noSleepingHeartRate: t("No heart rate was recorded in those sleep stages.", "这些睡眠阶段中没有心率记录。")
        case .noRestingHeartRate: t("Apple gave no value for this day.", "Apple 没有给出当天的数值。")
        case .metricMissing: t("A type of data this needs can't be read, or had nothing recorded by then.", "所需的某类数据无法读取，或到那时还没有任何记录。")
        case .sparseWindow: t("Fewer than 10 of the last 14 nights can be used.", "最近 14 晚中可用的不足 10 晚。")
        }
    }

    public func reason(_ r: BaselineReason, _ month: Baseline.Reference) -> String {
        switch r {
        case .insufficientBaseline: t("Not enough history yet: \(month.used) days with a value in the 30 before this one, and 14 are needed.",
                                      "历史还不够：此前 30 天中有 \(month.used) 天有数值，需要 14 天。")
        case .sparseWindow: t("Too few recent values: \(month.used) in the 30 days before this one, and 14 are needed.",
                              "最近的数值太少：此前 30 天中有 \(month.used) 个，需要 14 个。")
        case .lowDispersion, .zeroDispersion: t("The last 30 days hardly differ, so a comparison would exaggerate small steps.", "最近 30 天几乎没有差异，比较会夸大微小的变动。")
        case .noValue: t("There is no value for this day.", "当天没有数值。")
        case .incompleteReplay: incomplete
        }
    }

    private func reason(_ w: AssessmentReason.Weakness, _ day: Trends.Day, _ subject: Subject) -> String {
        let v = day.baseline.observation, month = day.baseline.month, isValue = subject == .value
        return switch w {
        case .incompleteReplay: incomplete
        case .fewHRVReadings, .fewSleepingHeartRateReadings:
            v.used == 1 ? t("Only 1 reading that night.", "当晚只有 1 个读数。") : t("Only \(v.used) readings that night.", "当晚只有 \(v.used) 个读数。")
        case .limitedSleepingHeartRateCoverage: t("The readings cover only part of the night.", "读数只覆盖了夜晚的一部分。")
        case .manyHRVExclusions: t("More HRV readings were left out than used.", "被排除的 HRV 读数多于使用的读数。")
        case .noSleepStages: v.signal == .sleepRegularity
            ? t("Several of the nights have no sleep stages.", "其中多个夜晚没有睡眠阶段。") : t("The night has no sleep stages.", "当晚没有睡眠阶段。")
        case .limitedRegularNights: t("Based on \(v.used) of 14 nights.", "基于 14 晚中的 \(v.used) 晚。")
        case .deviceChange: t("More than one watch made these values, and watches can differ.", "这些数值来自不止一块手表，而不同手表可能有差异。")
        case .incompleteReference: t("Some of the earlier values are incomplete or gone.", "之前的部分数值不完整或已不存在。")
        case .earlyBaseline: t("Fewer than 30 days with a value in the last 90.", "最近 90 天中有数值的不足 30 天。")
        case .limitedReference: t("Only \(month.used) of the last 30 days have a value.", "最近 30 天中只有 \(month.used) 天有数值。")
        case .iqrFallback: t("Many of the last 30 days are the same, so the usual range comes from a second method.", "最近 30 天中很多数值相同，因此平常范围改用第二种方法计算。")
        case .timeZoneChange: t("You changed time zone by two hours or more.", "时差变化达到两小时或以上。")
        case .watchFallback: t("The main watch you chose had no data, so another one was used.", "你选择的主手表没有数据，因此使用了另一块。")
        case .watchAmbiguous: isValue
            ? t("It isn't clear which watch was the main one at the end of the night.", "夜晚结束时哪一块是主手表并不明确。")
            : t("For many of the days, it isn't clear which watch was the main one.", "其中很多天的主手表并不明确。")
        case .sourceUncertain: isValue
            ? t("The readings didn't come from the main watch, or there was none.", "读数并非来自主手表，或没有主手表。")
            : t("Some of these values didn't come from the main watch, or there was none.", "其中部分数值并非来自主手表，或没有主手表。")
        case .timeZoneUncertain: isValue
            ? t("The time zone of this day is a guess.", "当天的时区是推测的。") : t("The time zone of many of the days is a guess.", "其中很多天的时区是推测的。")
        }
    }
}
