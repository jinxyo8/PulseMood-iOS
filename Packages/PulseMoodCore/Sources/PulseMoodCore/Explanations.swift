import Foundation

/// Everything in the results that can be tapped for an explanation.
public enum ExplanationTopic: String, CaseIterable, Identifiable, Sendable {
    case readingResults, reportStatus
    // Overview
    case hrv, heartRate, restingHeartRate, sleep, workouts, wristTemperature, respiratoryRate, steps
    case caffeine, water, mindful, devices, watchChanges
    // Sampling
    case sampleCounts, gapsAwake, gapsAsleep, hourlyChance, hrvBySituation
    // Coverage
    case wakingCoverage, leftOut, afterWorkout, maturity
    // Feasibility
    case overnightRecovery, longTermTrend, multiSignal, intradayLoad, continuousStress
    case proposedSettings, sparseSituations, sharedReports

    public var id: String { rawValue }

    public init(_ metric: MetricType) {
        self = switch metric {
        case .hrvSDNN: .hrv
        case .heartRate: .heartRate
        case .restingHeartRate: .restingHeartRate
        case .sleepAnalysis: .sleep
        case .workouts: .workouts
        case .wristTemperature: .wristTemperature
        case .respiratoryRate: .respiratoryRate
        case .stepCount: .steps
        case .dietaryCaffeine: .caffeine
        case .dietaryWater: .water
        case .mindfulSession: .mindful
        }
    }

    public init(_ feature: Feature) {
        self = switch feature {
        case .overnightRecovery: .overnightRecovery
        case .longTermTrend: .longTermTrend
        case .overnightMultiSignal: .multiSignal
        case .intradayLoad: .intradayLoad
        case .continuousStress: .continuousStress
        }
    }
}

/// Fixed, pre-written text. Only `yours` uses the report, and it only restates
/// what the audit measured. Neutral wording, no diagnosis.
public struct Explanation: Hashable, Sendable {
    public struct Term: Hashable, Sendable {
        public var name: String
        public var meaning: String
    }

    public var title: String
    /// What it is.
    public var what: String
    /// What the person's own results say.
    public var yours: String
    /// Meaning of each row, for tables whose rows need one.
    public var terms: [Term] = []
    /// General suggestions, never based on a judgement about the person.
    public var tips: [String] = []
    /// What not to conclude.
    public var limit: String

    public init(_ topic: ExplanationTopic, report r: AuditReport, language: ReportLanguage) {
        self = Writer(r: r, language: language).explanation(topic)
    }

    fileprivate init(_ title: String, what: String, yours: String, terms: [Term] = [], tips: [String] = [], limit: String) {
        self.title = title
        self.what = what
        self.yours = yours
        self.terms = terms
        self.tips = tips
        self.limit = limit
    }
}

private struct Writer {
    let r: AuditReport
    let language: ReportLanguage

    func t(_ en: String, _ zh: String) -> String { language == .chinese ? zh : en }
    func n(_ x: Double) -> String { Format.number(x, 0) }
    func pct(_ x: Double) -> String { Format.number(x * 100, 0) + "%" }
    func term(_ name: String, _ meaning: String) -> Explanation.Term { .init(name: name, meaning: meaning) }
    var noResult: String { t("There isn't enough data to show a result yet.", "目前数据不足，还没有结果。") }

    /// Joins sentences; Chinese needs no space between them.
    func join(_ parts: [String?]) -> String { parts.compactMap { $0 }.joined(separator: t(" ", "")) }

    // MARK: Shared wording

    func yours(_ metric: MetricType) -> String {
        guard let a = r.availability.first(where: { $0.metric == metric }) else { return noResult }
        let hidden = a.daysOutsideReadableRange > 0
            ? t("Another \(a.daysOutsideReadableRange) earlier days aren't shared with PulseMood, so they count as unknown, not missing.",
                "另有 \(a.daysOutsideReadableRange) 天较早的数据没有共享给 PulseMood，这些天算作未知，而不是缺失。") : nil
        guard a.hasData else {
            return join([t("PulseMood found nothing it could read. That can mean access is off, or that nothing was recorded. The app can't tell which.",
                           "PulseMood 没有找到可读取的数据。可能是没有开启权限，也可能是没有记录过，应用无法区分这两种情况。"), hidden])
        }
        if metric.isEventBased {
            return join([t("It was recorded on \(a.coveredDays) days. Days without it aren't a problem, because it only appears when you do it or log it.",
                           "有 \(a.coveredDays) 天有记录。没有记录的日子不算问题，因为只有你进行或手动记录时才会出现。"), hidden])
        }
        let share = pct(Double(a.coveredDays) / Double(max(1, a.daysInRange)))
        return join([t("You have it on \(a.coveredDays) of \(a.daysInRange) days since it first appeared in this period, or \(share).",
                       "从本时段首次出现算起，\(a.daysInRange) 天中有 \(a.coveredDays) 天有数据，占 \(share)。"), hidden])
    }

    var countsOnly: String {
        t("This row shows how much data you have. It says nothing about whether your readings are good or bad.",
          "这一行只表示你有多少数据，并不说明你的读数是好是坏。")
    }

    var wearTip: String {
        t("Wear the watch snugly, day and night, and pick a regular time to charge it, such as while you shower.",
          "白天和夜里都贴合佩戴手表，并固定一个充电时间，例如洗澡时。")
    }

    var hrvLimit: String {
        t("HRV differs a lot between people and tends to fall with age, so compare yourself only with your own past. Cutoffs you may see online often come from 24-hour recordings and don't apply to these short watch readings.",
          "HRV 因人而异，并且通常随年龄下降，所以只适合和你自己的过去比较。网上常见的标准值多来自 24 小时记录，不适用于手表的这种短时读数。")
    }

    func quantiles(_ q: Cadence.Quantiles?, longest: Double?) -> String {
        guard let q else { return noResult }
        return join([t("Half of your gaps were \(n(q.p50)) minutes or shorter, and 9 in 10 were \(n(q.p90)) minutes or shorter.",
                       "你的间隔有一半不超过 \(n(q.p50)) 分钟，十次中有九次不超过 \(n(q.p90)) 分钟。"),
                     longest.map { t("The longest was \(n($0)) minutes.", "最长的一次是 \(n($0)) 分钟。") }])
    }

    var gapTerms: [Explanation.Term] {
        [term(t("Half are within", "一半不超过"),
              t("The typical gap. Half are shorter, half are longer.", "典型间隔。一半比它短，一半比它长。")),
         term(t("75%, 90% and 95% are within", "75%、90%、95% 不超过"),
              t("Only the remaining 25%, 10% or 5% of gaps were longer than this.", "只有其余 25%、10% 或 5% 的间隔比它更长。")),
         term(t("Longest gap", "最长间隔"),
              t("The longest stretch without a single reading.", "连续没有任何读数的最长时间。"))]
    }

    func feature(_ f: Feature, _ en: String, _ zh: String, tips: [String], limit: String) -> Explanation {
        let row = r.feasibility.first { $0.feature == f }
        var yours = noResult
        if let row, !row.missingInputs.isEmpty {
            yours = t("\(row.advice(language)) Result: \(row.verdict.title(language)).",
                      "\(row.advice(language))结论：\(row.verdict.title(language))。")
        } else if let row, let m = row.measured, let needed = row.threshold {
            let show: (Double) -> String = { f == .longTermTrend ? t("\(n($0)) nights", "\(n($0)) 晚") : pct($0) }
            yours = t("Your data reaches \(show(m)). It needs \(show(needed)). Result: \(row.verdict.title(language)).",
                      "你的数据达到 \(show(m))，要求是 \(show(needed))。结论：\(row.verdict.title(language))。")
        } else if row?.verdict == .notViable {
            yours = t("The result is the same for everyone, whatever their data looks like.", "无论数据如何，所有人的结论都一样。")
        }
        return Explanation(f.title(language), what: t(en, zh), yours: yours, terms: verdictTerms, tips: tips, limit: limit)
    }

    var verdictTerms: [Explanation.Term] {
        [term(t("Go", "可行"), t("You have enough data for this feature.", "你的数据足够支持这项功能。")),
         term(t("Partial", "部分可行"), t("A simpler version is possible.", "可以做一个简化版本。")),
         term(t("Defer", "暂缓"), t("Not enough data yet. It can change as you wear the watch more.", "数据还不够。随着佩戴增多，结论可能改变。")),
         term(t("Not viable", "不可行"), t("The watch can't support it, however much you wear it.", "无论佩戴多少，手表都无法支持。"))]
    }

    var verdictLimit: String {
        t("\"Go\" is about the amount of data. It doesn't mean your health is good, and \"Defer\" doesn't mean it's bad.",
          "“可行”说的是数据量，并不代表你的健康状况好；“暂缓”也不代表不好。")
    }

    // MARK: Topics

    func explanation(_ topic: ExplanationTopic) -> Explanation {
        switch topic {
        case .readingResults:
            let go = r.feasibility.filter { $0.verdict == .go || $0.verdict == .partial }.count
            return Explanation(
                t("How to read these results", "如何看懂这些结果"),
                what: t("This version of PulseMood checks how much usable Health data you have. Later versions can only track your health well if that data is regular enough. Most numbers here count days, readings and gaps.",
                        "这个版本的 PulseMood 用来检查你有多少可用的健康数据。只有数据足够规律，以后的版本才能很好地跟踪你的健康。这里的大多数数字都是在统计天数、读数和间隔。"),
                yours: t("Your data can support \(go) of the 5 planned features. The Feasibility tab shows which ones.",
                         "你的数据可以支持 5 项计划功能中的 \(go) 项。“可行性”页面会显示是哪几项。"),
                terms: [
                    term(t("Overview", "概览"), t("Which kinds of data you have, and from which devices.", "你有哪些数据，来自哪些设备。")),
                    term(t("Sampling", "采样"), t("How often your watch measures HRV.", "手表多久测量一次 HRV。")),
                    term(t("Coverage", "覆盖"), t("How much of your waking day has a recent reading.", "你清醒的时间里，有多少时段有较新的读数。")),
                    term(t("Feasibility", "可行性"), t("Which future features your data can support.", "你的数据能支持哪些未来功能。")),
                ],
                tips: [wearTip],
                limit: t("Nothing here is a medical result. If something about your health worries you, talk to a doctor.",
                         "这里的任何内容都不是医学结论。如果你对自己的健康有担心，请咨询医生。"))

        case .reportStatus:
            return Explanation(
                t("How current this report is", "这份报告有多新"),
                what: t("PulseMood only reads your Health data when you tap Read. The line at the top says when this report was read, and whether a later read brought back less.",
                        "只有在你点按读取时，PulseMood 才会读取健康数据。顶部的一行说明这份报告是什么时候读取的，以及之后的读取是否缺少了数据。"),
                yours: r.noLongerReadable.isEmpty
                    ? t("This report covers \(r.firstDay) to \(r.lastDay). No type of data has disappeared since your earlier reads.",
                        "这份报告的时间范围是 \(r.firstDay) 至 \(r.lastDay)。与以前的读取相比，没有缺少任何类型。")
                    : r.partialNotice(language),
                terms: [term(t("Read from Health", "从“健康”读取"), t("New results from the read you just did.", "刚刚读取的新结果。")),
                        term(t("Saved report", "已保存的报告"), t("Results from an earlier read, opened from this iPhone.", "以前读取的结果，从这台 iPhone 中打开。")),
                        term(t("Last report", "上一份报告"), t("The newest read brought nothing back, so these are the older results.", "最近一次读取没有结果，所以显示的是旧结果。")),
                        term(t("Partial data", "数据不完整"), t("The read worked, but some types that used to be there are missing. Old readings are never mixed in to fill the gap.",
                                               "读取成功，但缺少一些以前有的类型。应用绝不会用旧读数来填补。"))],
                tips: [t("To check access, open Settings > Privacy & Security > Health > PulseMood, then read again.",
                         "要检查权限，请打开“设置”>“隐私与安全性”>“健康”>“PulseMood”，然后重新读取。")],
                limit: t("Apple doesn't tell apps whether access is off or there is simply no data, so PulseMood can't say which it is. If you removed that data yourself, the note goes away once the old records are outside the report's period.",
                         "苹果不会告诉应用是权限已关闭还是本来就没有数据，所以 PulseMood 无法判断原因。如果是你自己删除了这些数据，等旧记录超出报告的时间范围后，提示就会消失。"))

        case .hrv:
            return Explanation(
                t("Heart rate variability (HRV)", "心率变异性（HRV）"),
                what: t("The time between heartbeats is never exactly the same. HRV measures how much it varies, in milliseconds. \"SDNN\" is the name of the calculation Apple Watch uses. A higher value than your own usual often goes with being rested, and a lower one with stress, poor sleep or hard exercise.",
                        "两次心跳之间的时间从来不会完全相同。HRV 衡量这种变化有多大，单位是毫秒。“SDNN”是 Apple Watch 使用的计算方法。比你自己平时高，往往与休息充分有关；比平时低，往往与压力、睡眠不好或高强度运动有关。"),
                yours: yours(.hrvSDNN),
                tips: [wearTip,
                       t("Regular exercise, enough sleep and managing stress are linked with higher HRV over time.",
                         "规律运动、充足睡眠和调节压力，长期来看与较高的 HRV 有关。")],
                limit: hrvLimit)

        case .heartRate:
            return Explanation(
                t("Heart rate", "心率"),
                what: t("How many times your heart beats each minute. Your watch checks it through the day, and more often during workouts. PulseMood uses it to tell when you were resting and to double-check HRV readings.",
                        "心脏每分钟跳动的次数。手表全天都会测量，运动时更频繁。PulseMood 用它判断你什么时候在休息，并核对 HRV 读数。"),
                yours: yours(.heartRate), tips: [wearTip],
                limit: join([t("It changes from minute to minute with movement, emotion, caffeine and heat.", "它会随活动、情绪、咖啡因和气温随时变化。"), countsOnly]))

        case .restingHeartRate:
            return Explanation(
                t("Resting heart rate", "静息心率"),
                what: t("Your heart rate when you're calm and still. Apple works out one value a day and may correct it later. For most adults it's between 60 and 100 beats a minute, and often lower in people who are very fit.",
                        "你平静不动时的心率。Apple 每天计算一个数值，之后可能会修正。多数成年人在每分钟 60 到 100 次之间，体能很好的人通常更低。"),
                yours: yours(.restingHeartRate),
                tips: [t("Watch the trend over weeks in the Health app, not single days.", "在“健康”应用中看几周的趋势，不要只看某一天。"),
                       t("Talk to a doctor if it's regularly above 100, or often below 60 and you aren't a trained athlete. Do so promptly if you also faint, feel dizzy or get short of breath.",
                         "如果经常高于 100，或者你不是受过训练的运动员却经常低于 60，请咨询医生。如果还伴有晕厥、头晕或气短，请尽快就医。")],
                limit: countsOnly)

        case .sleep:
            return Explanation(
                t("Sleep", "睡眠"),
                what: t("When you fell asleep, when you woke, and the stages in between. PulseMood uses it to separate night readings from day readings. A night that runs past midnight counts once, on the day you wake up.",
                        "你何时入睡、何时醒来，以及中间的睡眠阶段。PulseMood 用它区分夜间和白天的读数。跨过午夜的一晚只算一次，记在醒来的那一天。"),
                yours: yours(.sleepAnalysis),
                tips: [t("Wear the watch to bed and turn on Track Sleep with Apple Watch.", "戴着手表睡觉，并打开“使用 Apple Watch 跟踪睡眠”。"),
                       t("Most adults need at least 7 hours. A steady bedtime, a cool dark room, and less alcohol and screen time before bed all help.",
                         "多数成年人每晚至少需要 7 小时。固定的就寝时间、凉爽黑暗的房间，以及睡前少喝酒、少看屏幕都有帮助。")],
                limit: countsOnly)

        case .workouts:
            return Explanation(
                t("Workouts", "体能训练"),
                what: t("Exercise sessions you recorded. Exercise lowers HRV for a while, so PulseMood sets aside readings taken soon after a workout.",
                        "你记录过的运动。运动会让 HRV 暂时下降，所以 PulseMood 会把运动后不久的读数放在一边。"),
                yours: yours(.workouts),
                tips: [t("Start a workout on your watch when you exercise. Otherwise a lower reading afterwards can look like stress.",
                         "运动时在手表上开始体能训练，否则运动后偏低的读数可能会被误认为压力。")],
                limit: t("Only recorded workouts count, so this may miss exercise you did without the watch.", "只统计记录过的运动，没戴手表时的运动可能不包括在内。"))

        case .wristTemperature:
            return Explanation(
                t("Wrist temperature during sleep", "睡眠时的手腕温度"),
                what: t("Your watch measures the temperature of your wrist while you sleep. It's most useful as a change from your own usual. Alcohol, exercise, the bedroom, illness and menstrual cycles can all move it.",
                        "手表在你睡觉时测量手腕温度。最有用的是它与你自己平时水平的差别。饮酒、运动、卧室环境、生病和月经周期都会影响它。"),
                yours: yours(.wristTemperature),
                tips: [t("It needs Apple Watch Series 8 or later, an Ultra, or SE 3, with Sleep Focus on for at least 4 hours a night. The first results take about 5 nights.",
                         "需要 Apple Watch Series 8 或更新机型、Ultra 或 SE 3，并且每晚开启睡眠专注模式至少 4 小时。大约 5 晚后才有结果。")],
                limit: join([t("It isn't a thermometer and can't detect a fever.", "它不是体温计，不能说明你是否发烧。"), countsOnly]))

        case .respiratoryRate:
            return Explanation(
                t("Breathing rate during sleep", "睡眠时的呼吸频率"),
                what: t("How many breaths you take each minute while asleep. It's usually steady from night to night, so PulseMood plans to use it alongside HRV, heart rate and temperature.",
                        "你睡觉时每分钟呼吸的次数。每晚通常比较稳定，所以 PulseMood 计划把它与 HRV、心率和温度一起使用。"),
                yours: yours(.respiratoryRate),
                tips: [t("It's recorded only when you wear the watch to sleep.", "只有戴着手表睡觉时才会记录。")],
                limit: countsOnly)

        case .steps:
            return Explanation(
                t("Steps", "步数"),
                what: t("Your watch and iPhone both count steps. PulseMood keeps one count when they overlap, and uses it to tell whether you were sitting still when a reading was taken.",
                        "手表和 iPhone 都会计步。两者重叠时，PulseMood 只保留一份，并用它判断测量时你是否静坐。"),
                yours: yours(.stepCount),
                limit: countsOnly)

        case .caffeine, .water:
            let isCaffeine = topic == .caffeine
            return Explanation(
                isCaffeine ? t("Caffeine", "咖啡因") : t("Water", "饮水"),
                what: isCaffeine
                    ? t("Caffeine you or another app logged in Health. A later version could compare it with your sleep.",
                        "你或其他应用在“健康”中记录的咖啡因。以后的版本可以把它与你的睡眠作比较。")
                    : t("Water you or another app logged in Health. This version only checks whether you have any.",
                        "你或其他应用在“健康”中记录的饮水。这个版本只检查是否有记录。"),
                yours: yours(isCaffeine ? .dietaryCaffeine : .dietaryWater),
                tips: [t("It's optional. Nothing in this version depends on it.", "这是可选的，这个版本的任何功能都不依赖它。")],
                limit: t("An empty day means nothing was logged. It doesn't mean you had none.", "没有记录只表示没有登记，并不表示你没有摄入。"))

        case .mindful:
            return Explanation(
                t("Mindful sessions", "正念训练"),
                what: t("Sessions from the Mindfulness app or similar apps. Slow breathing can raise HRV for a few minutes, so PulseMood sets aside readings taken during a session.",
                        "来自“正念”或类似应用的记录。缓慢呼吸会让 HRV 在几分钟内升高，所以 PulseMood 会把训练期间的读数放在一边。"),
                yours: yours(.mindfulSession),
                limit: t("Health doesn't say what kind of session it was, so PulseMood sets them all aside.", "“健康”不说明训练的类型，所以 PulseMood 会全部放在一边。"))

        case .devices:
            return Explanation(
                t("Devices", "设备"),
                what: t("Every device or app that added data. When two recorded the same moment, PulseMood uses the main watch so nothing is counted twice.",
                        "所有提供过数据的设备或应用。如果两个来源记录了同一时刻，PulseMood 会采用主手表的数据，避免重复计算。"),
                yours: t("Your data came from \(r.sources.count) sources.", "你的数据来自 \(r.sources.count) 个来源。"),
                tips: [t("Check that \"Main watch\" is on the watch you wear most. If it isn't, tap the right one. PulseMood remembers your choice if you keep a record.",
                         "确认“主手表”标在你最常戴的手表上。如果不是，点一下正确的那块。如果保存了记录，PulseMood 会记住你的选择。")],
                limit: t("Codes such as \"Watch7,5\" are Apple's internal model names, not a rating.", "“Watch7,5”这类代码是 Apple 的内部型号，不是评分。"))

        case .watchChanges:
            let changes = r.deviceEvents.filter(\.needsComparabilityReview).count
            return Explanation(
                t("Watch changes", "手表变化"),
                what: t("Days when a new watch or a new watchOS version first appeared. Either can change how often readings are taken, or how they're worked out.",
                        "新手表或新的 watchOS 版本首次出现的日期。两者都可能改变测量的频率或计算方式。"),
                yours: t("There were \(changes) changes in this period.", "这段时间内有 \(changes) 次变化。"),
                tips: [t("If your numbers jump on one of these dates, consider the change of watch or software first.",
                         "如果数字恰好在这些日期出现跳变，先考虑是不是手表或系统变化造成的。")],
                limit: t("A change here isn't a change in your body.", "这里的变化不等于你身体的变化。"))

        case .sampleCounts:
            let day = r.cadence.samplesPerDay?.p50, night = r.nights.hrvPerNightMedian
            return Explanation(
                t("Number of HRV readings", "HRV 读数的数量"),
                what: t("Apple Watch takes HRV readings by itself, a few times a day, mostly when you're still. These rows show how many you usually get.",
                        "Apple Watch 每天会自动测量几次 HRV，多在你静止时进行。这几行显示你通常能得到多少次。"),
                yours: day.map { d in
                    join([t("On a typical day you get \(n(d)) readings.", "你通常每天有 \(n(d)) 次读数。"),
                          night.map { t("On a typical night you get \(n($0)).", "通常每晚有 \(n($0)) 次。") }])
                } ?? noResult,
                tips: [wearTip],
                limit: t("More readings make the results more reliable. They don't mean you're healthier.", "读数越多，结果越可靠，但并不表示你更健康。"))

        case .gapsAwake:
            return Explanation(
                t("Gaps while awake", "清醒时的间隔"),
                what: t("How long your watch goes between HRV readings while you're awake. After \(n(r.recommendation.staleMinutes)) minutes without one, PulseMood treats your current state as unknown and doesn't guess.",
                        "你清醒时，手表两次 HRV 读数之间相隔多久。超过 \(n(r.recommendation.staleMinutes)) 分钟没有新读数，PulseMood 就会把当前状态视为未知，不作猜测。"),
                yours: quantiles(r.cadence.intervalMinutesAwake, longest: r.cadence.longestAwakeGapMinutes),
                terms: gapTerms, tips: [wearTip],
                limit: t("Long gaps are normal for Apple Watch. They aren't a sign of a health problem.", "对 Apple Watch 来说，间隔较长很正常，并不是健康问题的信号。"))

        case .gapsAsleep:
            return Explanation(
                t("Gaps while asleep", "睡眠时的间隔"),
                what: t("How long your watch goes between HRV readings while you sleep. Night readings are the steadiest, because you aren't moving, eating or working.",
                        "你睡觉时，手表两次 HRV 读数之间相隔多久。夜间读数最稳定，因为你没有活动、进食或工作。"),
                yours: quantiles(r.cadence.intervalMinutesAsleep, longest: r.cadence.longestAsleepGapMinutes),
                terms: gapTerms,
                tips: [t("Charge the watch before bed so it lasts the night.", "睡前给手表充电，保证它能用一整夜。")],
                limit: t("This measures the watch, not how well you slept.", "这衡量的是手表，不是你的睡眠质量。"))

        case .hourlyChance:
            let known = r.hourly.compactMap { h in h.probability.map { (h.hour, $0) } }
            let best = known.max { $0.1 < $1.1 }, worst = known.min { $0.1 < $1.1 }
            var yours = noResult
            if let best, let worst {
                yours = t("You're most likely to have a reading around \(best.0):00 (\(pct(best.1)) of days) and least likely around \(worst.0):00 (\(pct(worst.1))).",
                          "\(best.0):00 前后最可能有读数（\(pct(best.1)) 的日子），\(worst.0):00 前后最少（\(pct(worst.1))）。")
            }
            return Explanation(
                t("Chance of a reading, by hour", "各小时出现读数的概率"),
                what: t("Each bar is one hour of the day. A bar at 40% means that on 4 days out of 10 your watch took at least one usable HRV reading in that hour.",
                        "每根柱子代表一天中的一个小时。40% 表示十天里有四天，手表在这个小时内至少有一次可用的 HRV 读数。"),
                yours: yours,
                tips: [t("Low bars often match when the watch is charging or you're moving around.", "较低的柱子往往对应手表充电或你在走动的时间。")],
                limit: t("Tall bars mean more data in that hour, not more stress or better health.", "柱子高只表示那个小时数据多，不代表压力大或更健康。"))

        case .hrvBySituation:
            let rows = r.distributions.filter { $0.medianMs != nil }
            return Explanation(
                t("HRV by situation", "不同情境下的 HRV"),
                what: t("HRV changes with what you're doing, so PulseMood groups readings by situation. The first number is your middle value in milliseconds: half your readings were higher and half were lower.",
                        "HRV 会随你在做什么而变化，所以 PulseMood 按情境给读数分组。第一个数字是你的中间值，单位毫秒：一半读数比它高，一半比它低。"),
                yours: rows.isEmpty ? noResult
                    : t("You have readings in \(rows.count) of the \(ContextBucket.allCases.count) situations.", "\(ContextBucket.allCases.count) 种情境中，你在 \(rows.count) 种里有读数。"),
                terms: ContextBucket.allCases.map { term($0.title(language), situation($0)) },
                tips: [t("Compare a situation with itself over time. It's normal for night and day to differ.", "同一情境要和它自己的过去比较。夜间和白天不同很正常。")],
                limit: hrvLimit)

        case .wakingCoverage:
            let row = r.coverage.rows.first { $0.minutes == 120 }
            return Explanation(
                t("Waking time with a recent reading", "清醒时有较新读数的时间"),
                what: t("An HRV reading is only useful for a while. This shows how much of your waking day falls soon after one. \"All\" counts every reading. \"Usable\" leaves out workouts, mindful sessions and suspect readings.",
                        "一次 HRV 读数只在一段时间内有用。这里显示你清醒的时间里，有多少处在读数之后不久。“全部”包括所有读数，“可用”去掉了运动、正念训练和可疑读数。"),
                yours: row?.effective.map {
                    t("For \(pct($0)) of your waking time, there was a usable reading in the last 2 hours.", "你清醒的时间里，有 \(pct($0)) 在过去 2 小时内有可用读数。")
                } ?? noResult,
                terms: [term(t("Within 15–30 min", "15–30 分钟内"), t("Would be needed to follow you almost live. Apple Watch rarely manages this.", "几乎实时跟踪才需要。Apple Watch 很少能做到。")),
                        term(t("Within 60–120 min", "60–120 分钟内"), t("Enough for a rough picture of your day.", "足以大致了解你的一天。")),
                        term(t("Within 180 min", "180 分钟内"), t("The limit. Anything older counts as unknown.", "上限。更早的读数视为未知。"))],
                tips: [wearTip],
                limit: t("Low coverage is mostly down to how Apple Watch works, not to you.", "覆盖率低主要是 Apple Watch 的工作方式决定的，不是你的问题。"))

        case .leftOut:
            let total = r.coverage.removedByFilter.reduce(0) { $0 + $1.count }
            return Explanation(
                t("Readings left out", "未采用的读数"),
                what: t("Some daytime readings don't show your resting state, so they're kept out of comparisons. One reading can be left out for more than one reason.",
                        "有些日间读数不能反映你的静息状态，所以不参与比较。同一次读数可能有多个原因。"),
                yours: total == 0 ? t("None were left out.", "没有读数被排除。")
                    : t("The reasons below were applied \(total) times.", "下面这些原因共出现 \(total) 次。"),
                terms: [term(t("Soon after a workout", "运动后不久"), t("Exercise lowers HRV for a while.", "运动会让 HRV 暂时下降。")),
                        term(t("Paced breathing", "节奏呼吸"), t("Slow breathing raises HRV for a few minutes.", "缓慢呼吸会让 HRV 在几分钟内升高。")),
                        term(t("During a mindful session", "正念训练期间"), t("It may have involved slow breathing.", "训练中可能包含缓慢呼吸。")),
                        term(t("Suspect reading", "可疑读数"), t("So high or low that the watch probably slipped or misread.", "数值过高或过低，很可能是手表移位或误读。"))],
                tips: [t("If many are suspect, try a snugger band.", "如果可疑读数很多，试着把表带调紧一点。")],
                limit: t("Being left out doesn't mean a reading was dangerous.", "被排除并不表示读数有危险。"))

        case .afterWorkout:
            let first = r.workoutImpact.curve.first { $0.relativeChange != nil && $0.sampleCount >= 5 }
            return Explanation(
                t("HRV after a workout", "运动后的 HRV"),
                what: t("How far your HRV sits from its resting level in the minutes after exercise. −30% means it was 30% lower than at rest. It normally drops, then climbs back.",
                        "运动后的几分钟内，你的 HRV 与静息水平相差多少。−30% 表示比静息时低 30%。通常会先下降，再慢慢回升。"),
                yours: join([first.map {
                    t("\($0.fromMinute) to \($0.toMinute) minutes after a workout, yours was typically \(pct(abs($0.relativeChange!))) \($0.relativeChange! < 0 ? "lower" : "higher") than at rest.",
                      "运动后 \($0.fromMinute) 到 \($0.toMinute) 分钟，你的 HRV 通常比静息时\($0.relativeChange! < 0 ? "低" : "高") \(pct(abs($0.relativeChange!)))。")
                } ?? t("There are too few readings after workouts to describe a pattern.", "运动后的读数太少，还看不出规律。"),
                r.workoutImpact.isPersonalized
                    ? t("Based on your recovery, PulseMood suggests ignoring readings for \(n(r.workoutImpact.recommendedExclusionMinutes)) minutes afterwards.",
                        "根据你的恢复情况，PulseMood 建议忽略运动后 \(n(r.workoutImpact.recommendedExclusionMinutes)) 分钟内的读数。") : nil]),
                limit: t("Rows with only a few samples can swing widely, so don't read much into them.", "样本很少的行波动会很大，不必过度解读。"))

        case .maturity:
            let top = r.maturity.max { $0.tier < $1.tier }
            return Explanation(
                t("Baseline maturity", "基线成熟度"),
                what: t("A baseline is your own normal range. The more days PulseMood has seen, the more it can say. Each situation gets a level from L0 to L4.",
                        "基线就是你自己的正常范围。PulseMood 看到的天数越多，能说明的就越多。每种情境都有一个从 L0 到 L4 的等级。"),
                yours: top.map {
                    t("Your strongest is \"\($0.context.title(language))\" at \($0.tier.label), from \($0.validDays) days.",
                      "最成熟的是“\($0.context.title(language))”，等级 \($0.tier.label)，来自 \($0.validDays) 天。")
                } ?? noResult,
                terms: [term("L0", t("Under 7 days. Single readings only.", "少于 7 天，只能看单次读数。")),
                        term("L1", t("At least 7 days. Simple trends.", "至少 7 天，可以看简单趋势。")),
                        term("L2", t("At least 14 days. Rough comparison with your usual.", "至少 14 天，可以与平时大致比较。")),
                        term("L3", t("At least 30 days. Can spot unusual readings.", "至少 30 天，可以发现不寻常的读数。")),
                        term("L4", t("At least 60 days. Can judge very rare readings.", "至少 60 天，可以判断非常少见的读数。"))],
                tips: [t("Levels rise by themselves as you keep wearing the watch.", "只要坚持佩戴手表，等级会自己上升。")],
                limit: t("Daytime levels also need a minimum number of readings. A level describes your data, not your fitness.", "日间等级还要求最少读数。等级描述的是数据，不是你的体能。"))

        case .overnightRecovery:
            return feature(.overnightRecovery,
                "A daily look at how rested your body seems after a night, using HRV, sleeping heart rate and sleep. It needs both sleep and an HRV reading on most nights.",
                "每天根据 HRV、睡眠心率和睡眠，看看你的身体在一夜之后恢复得如何。需要大多数夜晚同时有睡眠记录和 HRV 读数。",
                tips: [t("Wear the watch to bed on most nights.", "大多数晚上戴着手表睡觉。")], limit: verdictLimit)
        case .longTermTrend:
            return feature(.longTermTrend,
                "Whether you're slowly getting more or less rested over weeks and months. It needs enough good nights in the last 90 days.",
                "看看几周到几个月里，你的恢复是在慢慢变好还是变差。需要最近 90 天里有足够多的有效夜晚。",
                tips: [t("If you're short, keep wearing the watch at night. The count grows by itself.", "如果还不够，坚持夜间佩戴，数量会自己增加。")], limit: verdictLimit)
        case .multiSignal:
            return feature(.overnightMultiSignal,
                "Compares several night signals at once: HRV, heart rate, breathing and wrist temperature. One odd number is often noise. Several together are more worth noticing.",
                "同时比较多个夜间信号：HRV、心率、呼吸和手腕温度。单个异常数字往往只是噪声，几个同时出现才更值得留意。",
                tips: [t("Turn on Sleep Focus at night so temperature is recorded, if your watch supports it.", "如果手表支持，夜间打开睡眠专注模式，以便记录温度。")],
                limit: join([verdictLimit, t("Even later, it could only say that something differs from your usual, not why.", "即使以后启用，它也只能说明与平时不同，不能说明原因。")]))
        case .intradayLoad:
            return feature(.intradayLoad,
                "A rough picture of how hard your body is working through the day. It needs a usable reading within 2 hours for at least 40% of your waking time.",
                "大致了解你的身体在一天中的负担。需要至少 40% 的清醒时间在 2 小时内有可用读数。",
                tips: [wearTip], limit: verdictLimit)
        case .continuousStress:
            return feature(.continuousStress,
                "Showing your stress live, minute by minute. Apple Watch measures HRV too rarely for that, so PulseMood won't offer it.",
                "逐分钟实时显示你的压力。Apple Watch 测量 HRV 的次数太少，做不到这一点，所以 PulseMood 不会提供。",
                tips: [], limit: t("Be careful with any app that claims to do this from Apple Watch readings alone.", "如果有应用声称只靠 Apple Watch 的读数就能做到，请谨慎看待。"))

        case .proposedSettings:
            let p = r.recommendation
            return Explanation(
                t("Proposed settings", "建议的设置"),
                what: t("Rules the next version would use to decide which readings to trust. You approve them before anything is fixed.",
                        "下一个版本用来判断哪些读数可信的规则。在你同意之前不会确定。"),
                yours: t("A reading would count as fresh for \(n(p.highFreshMinutes)) minutes and as out of date after \(n(p.staleMinutes)).",
                         "一次读数在 \(n(p.highFreshMinutes)) 分钟内算新，超过 \(n(p.staleMinutes)) 分钟算过期。"),
                terms: [term(t("Fresh up to", "新读数上限"), t("How long a reading is fully trusted.", "读数完全可信的时长。")),
                        term(t("Fairly fresh up to", "较新读数上限"), t("How long it's still useful, with less certainty.", "仍然有用、但把握较小的时长。")),
                        term(t("Out of date after", "过期时间"), t("When PulseMood stops using it for your current state.", "超过后不再用来表示当前状态。")),
                        term(t("Left out after a workout", "运动后忽略"), t("How long to ignore readings after exercise.", "运动后忽略读数的时长。")),
                        term(t("Compare days by", "日期对齐方式"), t("Whether days are lined up by the clock, by when you woke, or by when you fell asleep.", "按钟表时间、醒来时间还是入睡时间来对齐每一天。"))],
                limit: t("You don't need to change anything here.", "这里不需要你做任何更改。"))

        case .sparseSituations:
            let count = r.recommendation.sparseContexts.count
            return Explanation(
                t("Too few readings in some situations", "部分情境读数太少"),
                what: t("At your current pace, these situations wouldn't collect enough readings in 60 days to spot anything unusual.",
                        "按目前的速度，这些情境在 60 天内积累的读数不足以发现异常。"),
                yours: t("\(count) of 5 situations are affected.", "5 种情境中有 \(count) 种受影响。"),
                tips: [t("Wearing the watch during that part of the day is the only thing that helps.", "只有在那个时段佩戴手表才会有帮助。")],
                limit: t("This is common for daytime. Night readings usually matter more.", "这在白天很常见，夜间读数通常更重要。"))

        case .sharedReports:
            return Explanation(
                t("Shared reports", "分享报告"),
                what: t("A copy of these results to keep or show someone. It holds totals and averages, not individual readings.",
                        "这些结果的副本，可以留存或给别人看。只包含总数和平均值，不包含单次读数。"),
                yours: t("It covers \(r.firstDay) to \(r.lastDay).", "时间范围是 \(r.firstDay) 至 \(r.lastDay)。"),
                terms: [term(t("English / Chinese", "英文 / 中文"), t("A document for people to read.", "供人阅读的文档。")),
                        term("JSON", t("The same results for a computer program.", "供程序使用的同一份结果。"))],
                limit: t("It's still personal health information, so choose carefully who gets it.", "它仍然是个人健康信息，请谨慎选择分享对象。"))
        }
    }

    func situation(_ c: ContextBucket) -> String {
        switch c {
        case .overnightSleep: t("While you're asleep. The steadiest comparison.", "睡觉时。最稳定的比较对象。")
        case .postWake: t("The first hour after waking, if you're not moving much.", "醒来后的第一个小时，且活动不多。")
        case .morningSedentary: t("Sitting still before noon.", "中午之前静坐时。")
        case .afternoonSedentary: t("Sitting still from noon to 5 pm.", "中午到下午 5 点静坐时。")
        case .eveningSedentary: t("Sitting still from 5 pm until you sleep.", "下午 5 点到入睡前静坐时。")
        case .postWorkoutRecovery: t("Soon after exercise. Kept apart from the rest.", "运动后不久。与其他情境分开。")
        }
    }
}
