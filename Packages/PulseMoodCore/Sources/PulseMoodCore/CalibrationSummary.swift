import Foundation

/// What may be shared to set the v0.2 parameters: how often data is recorded, never what it says.
/// Rules: docs/algorithms/calibration-summary.md. A missing field was hidden, because too little data stands behind it.
public struct CalibrationSummary: Codable, Hashable, Sendable {
    /// A count, known only to within a group of five. Exact counts could be subtracted from one another
    /// to find a single night. `CalibrationTests.noSmallCountCanBeWorkedOut` tries every combination.
    public struct CountRange: Codable, Hashable, Sendable {
        public var low: Int
        public var high: Int

        /// `total` is a published total, so what is left over needs hiding as well.
        init(_ count: Int, of total: Int? = nil) {
            if count == 0 || count == total {
                (low, high) = (count, count)
            } else if count < 5 {
                (low, high) = (1, 4)
            } else if let total, total - count < 5 {
                (low, high) = (total - 4, total - 1)
            } else {
                low = count / 5 * 5
                high = min(low + 4, total.map { $0 - 5 } ?? .max)
            }
        }
    }

    public struct Nights: Codable, Hashable, Sendable {
        /// Always a multiple of five: up to four of the oldest nights are left out.
        public var total: Int
        public var withSleep: CountRange
        public var withHRV: CountRange
        public var withSleepingHeartRate: CountRange
        public var withBoth: CountRange
    }

    public struct Gaps: Codable, Hashable, Sendable {
        public var p50, p75, p90, p95: Int
    }

    public struct Coverage: Codable, Hashable, Sendable {
        public var minutes: Int
        public var allPercent: Int
        public var usablePercent: Int
    }

    public struct Situation: Codable, Hashable, Sendable {
        public var context: ContextBucket
        /// Nights for sleep, readings for the rest.
        public var observations: CountRange?
        public var maturity: String?
    }

    public struct Result: Codable, Hashable, Sendable {
        public var feature: Feature
        public var verdict: FeasibilityRow.Verdict?
    }

    /// Health-derived, so it is shared only when asked for.
    public struct Variation: Codable, Hashable, Sendable {
        /// Robust spread of one night's ln(SDNN), and how much one night resembles the next.
        public var spread: Double
        public var linkage: Double
    }

    public var schemaVersion = 1
    public var windowDays: Int
    public var nights: Nights?
    public var hrvReadingsPerDay: Int?
    public var hrvReadingsPerNight: Int?
    public var gapsAwake: Gaps?
    public var gapsAsleep: Gaps?
    public var coverage: [Coverage]
    public var situations: [Situation]
    public var restingHeartRatePercent: Int?
    public var leftOutPercent: Int?
    public var feasibility: [Result]
    public var variation: Variation?

    public func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}

/// The summary, with the optional part kept apart so that it can't be shared by accident.
public struct Calibration: Hashable, Sendable {
    let summary: CalibrationSummary
    let variation: CalibrationSummary.Variation?

    /// False with too few nights, or when they are too alike to compare.
    public var hasVariation: Bool { variation != nil }

    public func shared(includingVariation: Bool) -> CalibrationSummary {
        var out = summary
        if includingVariation { out.variation = variation }
        return out
    }
}

/// What the nights say, and which results may be told without narrowing a group of five down.
/// The audit's own results are never changed here, only shown or withheld.
struct NightDisclosure: Hashable {
    struct Counts: Hashable {
        var total, sleep, hrv, heartRate, both: Int
    }

    var nights: CalibrationSummary.Nights?
    var showsMaturity = false
    var showsRecovery = false
    var showsTrend = false
    var showsMultiSignal = false
    var allowsVariation = false

    /// The audit also has the older nights that `counted` leaves out. How many isn't published, so this
    /// takes the most there could be, `olderUpTo`, which is the worst case for every bound below. A result
    /// is shown only when every history that fits the published numbers would get the same one from the
    /// audit. The choice uses nothing else: comparing with the audit instead, or using the real number
    /// of older nights, would tell the reader something about them.
    init(counted c: Counts, olderUpTo older: Int) {
        guard c.total >= AuditEngine.minNights else { return }
        let nights = CalibrationSummary.Nights(
            total: c.total, withSleep: .init(c.sleep, of: c.total), withHRV: .init(c.hrv, of: c.total),
            withSleepingHeartRate: .init(c.heartRate, of: c.total), withBoth: .init(c.both, of: c.total))
        self.nights = nights
        let audited = c.total + older
        /// Whether a count of audited nights reaches a share of them. Nil when it can't be told.
        func reaches(_ share: Double, _ r: CalibrationSummary.CountRange) -> Bool? {
            let low = Double(r.low) / Double(audited) >= share
            return low == (Double(r.high + older) / Double(audited) >= share) ? low : nil
        }
        // Maturity and the trend look at the last 90 nights, but only the whole period is published.
        // All earlier nights may have had HRV, or none of them.
        let hrv = nights.withHRV
        let recentLow = max(0, hrv.low - max(0, audited - 90)), recentHigh = min(90, hrv.high + older)
        showsMaturity = MaturityTier.from(days: recentLow) == MaturityTier.from(days: recentHigh)
        showsTrend = (recentLow >= 60) == (recentHigh >= 60)
        // Losing heart rate limits a passing result. The published count shows only whether there is any.
        showsRecovery = switch reaches(0.7, hrv) {
        case false?: true
        case true?: nights.withSleepingHeartRate.low > 0
        case nil: false
        }
        // With enough nights of HRV and heart rate the result depends on a third signal, which isn't published.
        showsMultiSignal = reaches(0.6, nights.withBoth) == false
        allowsVariation = hrv.low >= AuditEngine.minVariationNights
    }
}

extension AuditEngine {
    /// Amounts of data are not enough: they must also come from `minDays` different days or nights,
    /// or one unusual day could decide what is shown.
    static let minNights = 10, minDays = 10, minGaps = 20, minReadings = 30
    static let minVariationNights = 30, minVariationPairs = 20

    public static func calibration(_ d: PreparedData, report r: AuditReport) -> Calibration {
        typealias S = CalibrationSummary
        let last = d.zones.day(d.snapshot.windowEnd.addingTimeInterval(-1))
        let total = r.nights.possibleNights / 5 * 5
        let counted = nightlyValues(d).filter { $0.day.number > last.number - total && $0.day <= last }
        let withHRV = counted.filter { $0.hrvCount > 0 }
        let shown = NightDisclosure(
            counted: .init(total: total, sleep: counted.count, hrv: withHRV.count,
                           heartRate: counted.filter { $0.sleepHR != nil }.count,
                           both: withHRV.filter { $0.sleepHR != nil }.count),
            olderUpTo: min(4, r.dayCount - total))

        let gaps = hrvGaps(d)
        func quantiles(_ x: [HRVGap]) -> S.Gaps? {
            guard x.count >= minGaps, Set(x.map(\.day)).count >= minDays,
                  let q = Cadence.Quantiles(x.map(\.minutes)) else { return nil }
            func whole(_ v: Double) -> Int { Int(v.rounded()) }
            return .init(p50: whole(q.p50), p75: whole(q.p75), p90: whole(q.p90), p95: whole(q.p95))
        }
        let daytime = d.hrv.filter { !$0.isAsleep }
        let situations = r.maturity.map { m -> S.Situation in
            m.context == .overnightSleep
                ? .init(context: m.context, observations: shown.nights?.withHRV, maturity: shown.showsMaturity ? m.tier.label : nil)
                : .init(context: m.context, observations: .init(m.validSamples), maturity: m.tier.label)
        }
        let usable = situations.filter { $0.context != .overnightSleep }.compactMap(\.observations)
        let coverage = r.coverage.reliableDays < minDays ? [] : r.coverage.rows.compactMap { row -> S.Coverage? in
            guard let raw = row.raw, let usable = row.effective else { return nil }
            return .init(minutes: row.minutes, allPercent: Int((raw * 100).rounded()), usablePercent: Int((usable * 100).rounded()))
        }

        let summary = S(
            windowDays: r.dayCount, nights: shown.nights,
            hrvReadingsPerDay: Set(d.hrv.map { d.zones.day($0.time) }).count < minDays ? nil
                : r.cadence.samplesPerDay.map { Int($0.p50.rounded()) },
            hrvReadingsPerNight: (shown.nights?.withSleep.low ?? 0) < minNights ? nil
                : Stats.median(counted.map { Double($0.hrvCount) }).map { Int($0.rounded()) },
            gapsAwake: quantiles(gaps.awake), gapsAsleep: quantiles(gaps.asleep),
            coverage: coverage,
            situations: situations,
            restingHeartRatePercent: sharedPercent(r.sedentaryOverlap, beside: usable, days: Set(daytime.map(\.day)).count),
            leftOutPercent: sharedPercent(Proportion(d.hrv.filter { !$0.isValid }.count, of: d.hrv.count),
                                          beside: usable, days: Set(d.hrv.map(\.day)).count),
            feasibility: r.feasibility.map { row in
                let isShown = switch row.feature {
                case .overnightRecovery: shown.showsRecovery
                case .longTermTrend: shown.showsTrend
                case .overnightMultiSignal: shown.showsMultiSignal
                case .intradayLoad: !coverage.isEmpty
                case .continuousStress: true
                }
                return .init(feature: row.feature, verdict: isShown ? row.verdict : nil)
            })
        return Calibration(summary: summary, variation: shown.allowsVariation ? variation(counted) : nil)
    }

    /// `usable` are the grouped counts shared next to it. Whether there are enough readings is judged by
    /// the low end of those groups: with the exact total, showing a percentage would say that the total
    /// is at least `minReadings`, which can pin down a small group. Steps of five are for the same reason.
    static func sharedPercent(_ p: Proportion, beside usable: [CalibrationSummary.CountRange], days: Int) -> Int? {
        guard usable.reduce(0, { $0 + $1.low }) >= minReadings, days >= minDays,
              !(1...4).contains(p.count), !(1...4).contains(p.total - p.count) else { return nil }
        return Int((p.fraction! * 20).rounded()) * 5
    }

    /// Pairs are neighbouring calendar nights, so a missed night never joins the two around it.
    private static func variation(_ nights: [Night]) -> CalibrationSummary.Variation? {
        let ln = Dictionary(nights.compactMap { n in n.medianSDNN.map { (n.day.number, log($0)) } }) { a, _ in a }
        let pairs = ln.keys.sorted().compactMap { day in ln[day + 1].map { (ln[day]!, $0) } }
        guard ln.count >= minVariationNights, pairs.count >= minVariationPairs,
              let scale = RobustScale(ln.keys.sorted().map { ln[$0]! }),
              let linkage = Stats.correlation(pairs) else { return nil }
        func rounded(_ x: Double) -> Double { (x * 100).rounded() / 100 }
        return .init(spread: rounded(scale.scale), linkage: rounded(linkage))
    }
}

extension CalibrationSummary {
    public struct Section: Hashable, Sendable {
        public struct Row: Hashable, Sendable {
            public var label: String
            public var value: String
        }
        public var title: String
        public var rows: [Row]
    }

    /// Every line of the summary. The preview and the shared document both use this list.
    public func sections(_ l: ReportLanguage) -> [Section] {
        let zh = l == .chinese
        func t(_ en: String, _ cn: String) -> String { zh ? cn : en }
        let hidden = t("Hidden, too little data", "已隐藏，数据太少")
        func count(_ r: CountRange?) -> String {
            guard let r else { return hidden }
            if (r.low, r.high) == (1, 4) { return t("Fewer than 5", "少于 5") }
            return r.low == r.high ? "\(r.low)" : "\(r.low)–\(r.high)"
        }
        func about(_ x: Int?) -> String { x.map { t("About \($0)%", "约 \($0)%") } ?? hidden }
        func gaps(_ name: String, _ g: Gaps?) -> [Section.Row] {
            guard let g else { return [.init(label: name, value: hidden)] }
            return [("50%", g.p50), ("75%", g.p75), ("90%", g.p90), ("95%", g.p95)].map {
                .init(label: name + t(", \($0) are within", "，\($0) 不超过"), value: t("\($1) min", "\($1) 分钟"))
            }
        }

        var out = [Section(title: t("Period", "时间范围"), rows: [
            .init(label: t("Days", "天数"), value: "\(windowDays)"),
            .init(label: t("Nights counted", "计入的夜晚"), value: nights.map { "\($0.total)" } ?? hidden),
        ])]
        if let nights {
            out.append(Section(title: t("Nights with", "有以下数据的夜晚"), rows: [
                .init(label: t("Sleep", "睡眠"), value: count(nights.withSleep)),
                .init(label: t("HRV", "心率变异性"), value: count(nights.withHRV)),
                .init(label: t("Sleeping heart rate", "睡眠心率"), value: count(nights.withSleepingHeartRate)),
                .init(label: t("HRV and sleeping heart rate", "心率变异性和睡眠心率"), value: count(nights.withBoth)),
            ]))
        }
        out.append(Section(title: t("How often HRV is recorded", "心率变异性的记录频率"), rows: [
            .init(label: t("Readings on a typical day", "通常每天的读数"), value: hrvReadingsPerDay.map(String.init) ?? hidden),
            .init(label: t("Readings on a typical night", "通常每晚的读数"), value: hrvReadingsPerNight.map(String.init) ?? hidden),
        ] + gaps(t("Gaps awake", "清醒时的间隔"), gapsAwake) + gaps(t("Gaps asleep", "睡眠时的间隔"), gapsAsleep)))
        out.append(Section(title: t("Waking time with a recent HRV reading", "有近期心率变异性读数的清醒时间"),
                           rows: coverage.isEmpty ? [.init(label: t("All cut-offs", "所有时限"), value: hidden)] : coverage.map {
            .init(label: t("Within \($0.minutes) min", "\($0.minutes) 分钟内"),
                  value: t("\($0.allPercent)% all, \($0.usablePercent)% usable", "全部 \($0.allPercent)%，可用 \($0.usablePercent)%"))
        }))
        out.append(Section(title: t("Usable data by situation", "各情境的可用数据"), rows: situations.map { s in
            let unit = s.context == .overnightSleep ? t("nights", "晚") : t("readings", "个读数")
            let value = s.observations == nil ? hidden
                : count(s.observations) + " " + unit + t(", ", "，") + (s.maturity ?? t("level hidden", "成熟度已隐藏"))
            return .init(label: s.context.title(l), value: value)
        }))
        out.append(Section(title: t("HRV readings", "心率变异性读数"), rows: [
            .init(label: t("Daytime, with a resting heart rate", "日间，且有静坐心率"), value: about(restingHeartRatePercent)),
            .init(label: t("Left out, for any reason", "因任何原因未采用"), value: about(leftOutPercent)),
        ]))
        out.append(Section(title: t("What the data can support", "数据能支持的功能"), rows: feasibility.map {
            .init(label: $0.feature.title(l), value: $0.verdict?.title(l) ?? t("Hidden, the counts shown can't confirm it", "已隐藏，所示计数无法确认"))
        }))
        if let variation {
            out.append(Section(title: t("Night-to-night HRV variation (from your health data)", "夜间心率变异性的波动（来自你的健康数据）"), rows: [
                .init(label: t("Spread", "离散度"), value: Format.number(variation.spread, 2)),
                .init(label: t("Likeness of one night to the next", "相邻夜晚的相似程度"), value: Format.number(variation.linkage, 2)),
            ]))
        }
        return out
    }

    /// How single nights are protected, and how far that goes.
    public static func privacyNote(_ l: ReportLanguage) -> String {
        l == .chinese
            ? "为降低暴露个别夜晚的风险，计数以五个为一组显示，部分结果会隐藏，并可能舍去最早的最多四晚。完整报告不受影响。摘要仍来自健康数据，不能保证匿名。"
            : "To make single nights harder to pick out, counts are shown in groups of five, some results are hidden, and up to four of the oldest nights may be left out. The full report doesn't change. The summary still comes from health data and isn't guaranteed to be anonymous."
    }

    public func markdown(_ l: ReportLanguage) -> String {
        let zh = l == .chinese
        let intro = (zh ? "格式版本 \(schemaVersion)。说明数据的记录频率，不含健康读数、日期或设备名称。"
            : "Format \(schemaVersion). Shows how often data is recorded, without health readings, dates or device names. ") + Self.privacyNote(l)
        return (["# " + (zh ? "PulseMood 校准摘要" : "PulseMood calibration summary"), intro] + sections(l).map { s in
            "## \(s.title)\n\n" + s.rows.map { "- \($0.label)" + (zh ? "：" : ": ") + $0.value }.joined(separator: "\n")
        }).joined(separator: "\n\n") + "\n"
    }
}
