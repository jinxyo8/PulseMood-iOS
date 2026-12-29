import Foundation

public enum ReportLanguage: String, CaseIterable, Sendable { case english, chinese }

extension AuditReport {
    /// The report as a readable document, for sharing or printing.
    public func markdown(_ language: ReportLanguage) -> String {
        let zh = language == .chinese
        func t(_ en: String, _ cn: String) -> String { zh ? cn : en }
        func pct(_ x: Double?) -> String { x.map { Format.number($0 * 100, 1) + "%" } ?? "–" }
        func num(_ x: Double?, _ digits: Int = 1) -> String { x.map { Format.number($0, digits) } ?? "–" }
        func table(_ head: [String], _ rows: [[String]]) -> String {
            func line(_ cells: [String]) -> String { "| " + cells.joined(separator: " | ") + " |" }
            let rule = line(head.map { _ in "---" })
            return ([line(head), rule] + rows.map(line)).joined(separator: "\n")
        }
        func quantiles(_ q: Cadence.Quantiles?) -> [String] { [num(q?.p50), num(q?.p75), num(q?.p90), num(q?.p95)] }

        var out: [String] = []
        out.append("# " + t("PulseMood Phase 0 data audit", "PulseMood 第 0 阶段数据审计"))
        out.append(t("Window: \(firstDay) to \(lastDay), \(dayCount) days, \(timeZoneId). Algorithm \(parameters.algorithmVersion), parameters \(parameters.parameterVersion).",
                     "时间范围：\(firstDay) 至 \(lastDay)，共 \(dayCount) 天，时区 \(timeZoneId)。算法版本 \(parameters.algorithmVersion)，参数版本 \(parameters.parameterVersion)。"))

        if let notice = readNotice(language) { out.append(notice) }
        if !noLongerReadable.isEmpty { out.append("**" + partialNotice(language) + "**") }

        out.append("## " + t("Go / No-Go", "可行性结论"))
        out.append(table([t("Feature", "功能"), t("Verdict", "结论"), t("Measured", "实测"), t("Needed", "门槛"), t("What it means", "说明")],
            feasibility.map { row in
                let isDays = row.feature == .longTermTrend
                let show: (Double?) -> String = { v in isDays ? num(v, 0) + (v == nil ? "" : t(" days", " 天")) : pct(v) }
                return [row.feature.title(language), row.verdict.title(language), show(row.measured), show(row.threshold),
                        row.advice(language)]
            }))

        out.append("## " + t("Data availability", "数据可用性"))
        out.append(table([t("Data type", "数据类型"), t("Readable range", "可读范围"), t("Covered days", "有数据天数"),
                          t("Avg samples/day", "日均样本数"), t("Missing-day rate", "缺失天数比例"),
                          t("Not permitted", "未授权天数")],
            availability.map { a in
                [a.metric.name(language),
                 a.hasData ? "\(a.firstSampleDay!) – \(a.lastSampleDay!)"
                    : MetricAvailability.noDataNotice(language),
                 a.hasData ? "\(a.coveredDays) / \(a.daysInRange)" : "–", num(a.samplesPerDay), pct(a.missingDayRate),
                 "\(a.daysOutsideReadableRange)"]
            }))

        out.append("## " + t("Devices", "设备"))
        out.append(table([t("Source", "来源"), t("Model", "型号"), t("OS versions", "系统版本"), t("Range", "时间范围"), t("Records", "记录数")],
            sources.map { [$0.bundleId + ($0.isPrimaryWatch ? t(" (main watch)", "（主手表）") : ""), $0.deviceModel,
                           $0.osVersions.joined(separator: ", "), "\($0.firstDay) – \($0.lastDay)", "\($0.sampleCount)"] }))
        if let watch = chosenWatchWithoutData {
            out.append(t("The chosen main watch, \(watch), has no data in this period.", "所选主手表 \(watch) 在这段时间内没有数据。"))
        }
        let changes = deviceEvents.filter(\.needsComparabilityReview).count
        if changes > 0 {
            out.append(t("The watch model or watchOS version changed \(changes) time(s). Baselines before and after may not be comparable.",
                         "手表型号或 watchOS 版本变更了 \(changes) 次，变更前后的基线可能不可直接比较。"))
        }

        out.append("## " + t("Nights", "夜间"))
        out.append(table([t("Measure", "指标"), t("Value", "数值")], [
            [t("Possible nights", "可能的夜晚数"), "\(nights.possibleNights)"],
            [t("With sleep", "有睡眠记录"), "\(nights.nightsWithSleep)"],
            [t("With sleep and HRV", "有睡眠和 HRV"), "\(nights.nightsWithHRV)"],
            [t("With HRV, heart rate and temperature or respiration", "有 HRV、心率，以及体温或呼吸"), "\(nights.nightsWithMultiSignal)"],
            [t("HRV samples per night (P10 / median / P90)", "每晚 HRV 样本数（P10 / 中位数 / P90）"),
             "\(num(nights.hrvPerNightP10)) / \(num(nights.hrvPerNightMedian)) / \(num(nights.hrvPerNightP90))"],
            [t("Long sleeps ending outside 03:00–15:00", "在 03:00–15:00 之外结束的长睡眠"), "\(nights.longSleepsOutsideWakeWindow)"],
        ]))

        out.append("## " + t("HRV sampling", "HRV 采样"))
        out.append(table([t("Measure", "指标"), "P50", "P75", "P90", "P95"], [
            [t("Samples per day", "每日样本数")] + quantiles(cadence.samplesPerDay),
            [t("Gap while awake (min)", "清醒时间隔（分钟）")] + quantiles(cadence.intervalMinutesAwake),
            [t("Gap while asleep (min)", "睡眠时间隔（分钟）")] + quantiles(cadence.intervalMinutesAsleep),
        ]))
        out.append(t("Longest gap: \(num(cadence.longestAwakeGapMinutes, 0)) min awake, \(num(cadence.longestAsleepGapMinutes, 0)) min asleep.",
                     "最长间隔：清醒时 \(num(cadence.longestAwakeGapMinutes, 0)) 分钟，睡眠时 \(num(cadence.longestAsleepGapMinutes, 0)) 分钟。"))
        out.append(table([t("Hour", "小时"), t("Chance of a valid HRV sample", "出现有效 HRV 样本的概率")],
            hourly.map { ["\($0.hour):00", pct($0.probability)] }))

        out.append("## " + t("Waking coverage", "清醒时段覆盖率"))
        out.append(table([t("Freshness cutoff", "新鲜度上限"), t("Raw", "原始"), t("Effective", "有效"), t("Raw, days without clear sleep times", "原始（睡眠边界不明的日子）")],
            coverage.rows.map { ["≤ \($0.minutes) min", pct($0.raw), pct($0.effective), pct($0.rawOnUnreliableDays)] }))
        out.append(t("Based on \(coverage.reliableDays) days with clear sleep times; \(coverage.unreliableDays) days without them are kept separate.",
                     "基于 \(coverage.reliableDays) 个睡眠边界明确的日子；另有 \(coverage.unreliableDays) 天边界不明，单独统计。"))
        out.append(table([t("Daytime samples removed", "被剔除的日间样本"), t("Count", "数量")],
            coverage.removedByFilter.map { [$0.flag.rawValue, "\($0.count)"] }))

        out.append("## " + t("Workouts", "运动影响"))
        out.append(table([t("Daytime HRV after a workout", "运动后的日间 HRV"), t("Share", "占比")], [
            [t("within 30 min", "30 分钟内"), pct(workoutImpact.within30.fraction)],
            [t("within 60 min", "60 分钟内"), pct(workoutImpact.within60.fraction)],
            [t("within 90 min", "90 分钟内"), pct(workoutImpact.within90.fraction)],
        ]))
        out.append(table([t("Minutes after workout", "运动后分钟数"), t("Samples", "样本数"), t("Change from resting", "相对静息变化")],
            workoutImpact.curve.map { ["\($0.fromMinute)–\($0.toMinute)", "\($0.sampleCount)", pct($0.relativeChange)] }))

        out.append("## " + t("HRV distribution", "HRV 分布"))
        out.append(table([t("Context", "情境"), "n", t("Median ms", "中位数 ms"), "MAD ln", t("Skew raw", "偏度 原始"), t("Skew ln", "偏度 ln"), t("Outliers", "离群值")],
            distributions.map { [$0.context.title(language), "\($0.sampleCount)", num($0.medianMs), num($0.madLn, 3),
                                 num($0.rawSkewness, 2), num($0.lnSkewness, 2), pct($0.upperTailOutliers.fraction)] }))
        out.append(table([t("Time coordinate", "时间坐标"), t("Within-group variance", "组内方差")],
            coordinates.entries.map { [$0.coordinate.title(language), num($0.pooledVariance, 4)] }))
        out.append(t("Daytime HRV samples inside a valid resting window: \(pct(sedentaryOverlap.fraction)).",
                     "落在有效静坐窗口内的日间 HRV 样本：\(pct(sedentaryOverlap.fraction))。"))

        out.append("## " + t("Baseline maturity", "基线成熟度"))
        out.append(table([t("Context", "情境"), t("Days", "天数"), t("Samples", "样本数"), t("Tier", "等级"), t("Reaches L3 within 60 days", "60 天内可达 L3")],
            maturity.map { [$0.context.title(language), "\($0.validDays)", "\($0.validSamples)", $0.tier.label,
                            $0.reachesL3In60Days ? t("yes", "是") : t("no", "否")] }))

        out.append("## " + t("Proposed Phase 1 parameters", "第 1 阶段参数建议"))
        out.append(t("These are proposals. Nothing is locked until you confirm it.", "以下均为建议，在你确认之前不会锁定。"))
        let r = recommendation
        out.append(table([t("Parameter", "参数"), t("Proposal", "建议值")], [
            [t("Freshness: high / medium / stale (min)", "新鲜度：高 / 中 / 过期（分钟）"),
             "\(num(r.highFreshMinutes, 0)) / \(num(r.mediumFreshMinutes, 0)) / \(num(r.staleMinutes, 0))"],
            [t("Observed awake gaps P50 / P75 / P90 (min)", "实测清醒间隔 P50 / P75 / P90（分钟）"),
             "\(num(r.observedAwakeIntervals?.p50, 0)) / \(num(r.observedAwakeIntervals?.p75, 0)) / \(num(r.observedAwakeIntervals?.p90, 0))"],
            [t("Exclusion after a workout (min)", "运动后剔除窗口（分钟）"),
             num(r.workoutExclusionMinutes, 0) + (workoutImpact.isPersonalized ? "" : t(" (default, too little data)", "（默认值，数据不足）"))],
            [t("Main time coordinate", "主时间坐标"),
             r.primaryCoordinate.title(language) + (coordinates.best == nil ? t(" (default, no clear winner)", "（默认值，无明显优势）") : "")],
            [t("Contexts too sparse for L3 in 60 days", "60 天内无法达到 L3 的情境"),
             r.sparseContexts.isEmpty ? t("none", "无") : r.sparseContexts.map { $0.title(language) }.joined(separator: ", ")],
        ]))
        return out.joined(separator: "\n\n") + "\n"
    }
}

extension AuditReport {
    /// When the data was read. After a failed read it also says that these are not new results.
    public func readNotice(_ l: ReportLanguage) -> String? {
        guard let status = readStatus else { return nil }
        let zh = l == .chinese
        let style = Date.ISO8601FormatStyle(dateTimeSeparator: .space, timeZone: TimeZone(identifier: timeZoneId) ?? .gmt)
            .year().month().day().time(includingFractionalSeconds: false)
        func time(_ date: Date) -> String { String(date.formatted(style).prefix(16)) }
        let read = zh ? "数据读取时间：\(time(status.readAt))。" : "Read from Health on \(time(status.readAt))."
        guard let failed = status.failedAttempt else { return read }
        let why = switch failed.outcome {
        case .noData: zh ? "没有找到可读数据" : "found no readable data"
        case .error: zh ? "没有完成" : "didn't finish"
        }
        return zh ? "**上一次的报告，不是新结果。** \(read)\(time(failed.date)) 的读取\(why)。"
            : "**Last report, not new results.** \(read) The read on \(time(failed.date)) \(why)."
    }

    /// Names what a partial read lacks, main types first, without guessing at the reason.
    public func partialNotice(_ l: ReportLanguage) -> String {
        let zh = l == .chinese
        func names(_ metrics: [MetricType]) -> String { metrics.map { $0.name(l) }.joined(separator: zh ? "、" : ", ") }
        let core = noLongerReadable.filter(\.isCore), other = noLongerReadable.filter { !$0.isCore }
        return [zh ? "数据不完整。以下类型以前能读到，这次没有。" : "Partial data. Earlier reads had these types and this one doesn't.",
                core.isEmpty ? nil : (zh ? "主要数据：\(names(core))。" : "Main data: \(names(core))."),
                other.isEmpty ? nil : (zh ? "其他数据：\(names(other))。" : "Other data: \(names(other))."),
                zh ? "需要这些数据的结论已下调。" : "Results that need them are marked down."]
            .compactMap { $0 }.joined(separator: zh ? "" : " ")
    }
}

extension MetricType {
    public func name(_ l: ReportLanguage) -> String {
        guard l == .chinese else { return displayName }
        return switch self {
        case .hrvSDNN: "心率变异性"
        case .heartRate: "心率"
        case .restingHeartRate: "静息心率"
        case .sleepAnalysis: "睡眠"
        case .workouts: "运动"
        case .wristTemperature: "睡眠手腕温度"
        case .respiratoryRate: "呼吸频率"
        case .stepCount: "步数"
        case .dietaryCaffeine: "咖啡因"
        case .dietaryWater: "饮水"
        case .mindfulSession: "正念训练"
        }
    }
}

public enum Format {
    /// Fixed decimals with a dot, whatever the device locale.
    public static func number(_ x: Double, _ digits: Int) -> String {
        guard x.isFinite else { return "–" }
        let text = String(format: "%.\(digits)f", x)
        // Avoid "-0.0".
        return Double(text) == 0 && text.hasPrefix("-") ? String(text.dropFirst()) : text
    }
}

extension Feature {
    public func title(_ l: ReportLanguage) -> String {
        let zh = l == .chinese
        return switch self {
        case .overnightRecovery: zh ? "每日夜间恢复评估" : "Daily overnight recovery"
        case .longTermTrend: zh ? "长期恢复趋势（30/90 天）" : "Long-term recovery trend (30/90 days)"
        case .overnightMultiSignal: zh ? "夜间多信号异常检测" : "Overnight multi-signal anomalies"
        case .intradayLoad: zh ? "日间生理负荷" : "Intraday physiological load"
        case .continuousStress: zh ? "持续实时压力监测" : "Continuous real-time stress"
        }
    }
}

extension FeasibilityRow.Verdict {
    public func title(_ l: ReportLanguage) -> String {
        let zh = l == .chinese
        return switch self {
        case .go: zh ? "可行" : "Go"
        case .partial: zh ? "部分可行" : "Partial"
        case .defer: zh ? "暂缓" : "Defer"
        case .notViable: zh ? "不可行" : "Not viable"
        }
    }
}

extension FeasibilityRow {
    public func advice(_ l: ReportLanguage) -> String {
        let zh = l == .chinese
        if !missingInputs.isEmpty {
            let names = missingInputs.map { $0.name(l) }.joined(separator: zh ? "、" : ", ")
            return verdict == .defer
                ? (zh ? "本次读取缺少：\(names)，无法判断。" : "Can't be judged. This read is missing: \(names).")
                : (zh ? "结论已下调。本次读取缺少：\(names)。" : "Marked down. This read is missing: \(names).")
        }
        if verdict == .go { return zh ? "达到门槛。" : "Meets the threshold." }
        return switch feature {
        case .overnightRecovery: zh ? "先检查夜间佩戴手表的习惯。" : "Check overnight watch wear first."
        case .longTermTrend: zh ? "延长预热期，再启用 L3/L4。" : "Extend the warm-up before enabling L3/L4."
        case .overnightMultiSignal:
            verdict == .partial
                ? (zh ? "只使用 HRV 和睡眠心率两个信号。" : "Use two signals only: HRV and sleeping heart rate.")
                : (zh ? "夜间数据不足。" : "Not enough overnight data.")
        case .intradayLoad: zh ? "改为可选的单次查看，优先做夜间恢复。" : "Make it an optional spot check and put overnight recovery first."
        case .continuousStress: zh ? "Apple Watch 的被动采样不支持，永久排除。" : "Passive Apple Watch sampling cannot support it. Permanently excluded."
        }
    }
}

extension ContextBucket {
    public func title(_ l: ReportLanguage) -> String {
        let zh = l == .chinese
        return switch self {
        case .overnightSleep: zh ? "夜间睡眠" : "Overnight sleep"
        case .postWake: zh ? "醒后 1 小时" : "First hour awake"
        case .morningSedentary: zh ? "上午静坐" : "Morning, resting"
        case .afternoonSedentary: zh ? "下午静坐" : "Afternoon, resting"
        case .eveningSedentary: zh ? "晚间静坐" : "Evening, resting"
        case .postWorkoutRecovery: zh ? "运动后恢复" : "After a workout"
        }
    }
}

extension CoordinateComparison.Coordinate {
    public func title(_ l: ReportLanguage) -> String {
        let zh = l == .chinese
        return switch self {
        case .localClock: zh ? "当地时间" : "Local clock time"
        case .sinceWake: zh ? "醒来后时长" : "Time since waking"
        case .sinceSleepOnset: zh ? "入睡后时长" : "Time since falling asleep"
        }
    }
}
