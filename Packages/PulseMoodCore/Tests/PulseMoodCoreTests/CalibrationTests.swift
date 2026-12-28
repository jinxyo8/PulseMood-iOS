import Foundation
import Testing
@testable import PulseMoodCore

/// The summary carries counts and shares, and no small count can be worked out from it.
@Suite struct CalibrationTests {
    typealias Range = CalibrationSummary.CountRange

    static func calibration(_ s: HealthSnapshot, noLongerReadable: [MetricType] = []) -> Calibration {
        let d = PreparedData(snapshot: s)
        return AuditEngine.calibration(d, report: AuditEngine.run(d, noLongerReadable: noLongerReadable))
    }
    static let full = calibration(SyntheticData.snapshot(days: 90, endingAt: at("2026-06-01 00:00")))
    static let empty = calibration(window("2026-03-01 00:00", "2026-06-01 00:00"))

    @Test func countsAreShownInFives() {
        func shown(_ n: Int, _ total: Int?) -> [Int] { let r = Range(n, of: total); return [r.low, r.high] }
        #expect(shown(0, 90) == [0, 0] && shown(90, 90) == [90, 90])
        #expect(shown(1, 90) == [1, 4] && shown(4, 90) == [1, 4] && shown(5, 90) == [5, 9])
        #expect(shown(84, 90) == [80, 84] && shown(85, 90) == [85, 85])
        #expect(shown(86, 90) == [86, 89] && shown(89, 90) == [86, 89])
        #expect(shown(312, nil) == [310, 314] && shown(3, nil) == [1, 4])
    }

    // MARK: Privacy

    /// Every possible history is a split of the counted nights into five kinds. The older nights that the
    /// summary leaves out change only how careful it is.
    struct Split: Hashable {
        var none, sleepOnly, hrvOnly, hrOnly, both: Int
        var older = 0

        var isPossible: Bool { min(none, sleepOnly, hrvOnly, hrOnly, both) >= 0 }
        var total: Int { none + sleepOnly + hrvOnly + hrOnly + both }
        var says: NightDisclosure {
            .init(counted: .init(total: total, sleep: total - none, hrv: hrvOnly + both, heartRate: hrOnly + both, both: both), olderUpTo: older)
        }
        /// Every count of nights that could be asked about.
        var groups: [Int] {
            [none, sleepOnly, hrvOnly, hrOnly, both, total - none, hrvOnly + both, hrOnly + both,
             total - hrvOnly - both, total - hrOnly - both, total - both, total - none - both,
             sleepOnly + hrvOnly, sleepOnly + hrOnly, hrvOnly + hrOnly, none + sleepOnly]
        }
    }

    /// Plays the reader: groups every possible history by what the app would say, then checks that
    /// nothing said pins a count of nights down to one number from 1 to 4.
    @Test(arguments: [10, 15, 20, 25], [0, 4])
    func noSmallCountCanBeWorkedOut(total: Int, older: Int) {
        var seen: [NightDisclosure: (low: [Int], high: [Int])] = [:]
        for a in 0...total { for b in 0...(total - a) { for c in 0...(total - a - b) { for d in 0...(total - a - b - c) {
            let s = Split(none: a, sleepOnly: b, hrvOnly: c, hrOnly: d, both: total - a - b - c - d, older: older)
            let says = s.says, groups = s.groups
            if var x = seen[says] {
                for (i, n) in groups.enumerated() { x.low[i] = min(x.low[i], n); x.high[i] = max(x.high[i], n) }
                seen[says] = x
            } else {
                seen[says] = (groups, groups)
            }
        } } } }
        let exposed = seen.values.flatMap { s in zip(s.low, s.high).filter { $0 == $1 && (1...4).contains($0) } }
        #expect(exposed.isEmpty)
    }

    /// Too many histories to try them all for real periods, so this starts from those beside every limit.
    /// For each small count it looks for another history that the app would describe in the same words.
    @Test(arguments: [84, 85, 88, 89, 90, 91, 94, 178, 180, 182, 364, 365, 366])
    func smallCountsStayHiddenBesideEveryLimit(nights: Int) {
        let total = nights / 5 * 5, older = nights % 5
        let limits = [0, 5, 7, 10, 14, 30, 60, total * 6 / 10, total * 7 / 10, total - 5, total]
        let hrvCounts = Set(limits.flatMap { [$0 - 1, $0, $0 + 1] } + [4, total - 4]).filter { (0...total).contains($0) }
        let steps = [0, 1, -1, 2, -2, 3, -3, 4, -4]
        var exposed: [Split] = [], tried = 0
        for hrv in hrvCounts.sorted() { for hrvOnly in [0, 1, 4, 5] { for hrOnly in [0, 1, 4, 5] { for sleepOnly in [0, 1, 4] {
            let s = Split(none: total - hrv - hrOnly - sleepOnly, sleepOnly: sleepOnly, hrvOnly: hrvOnly, hrOnly: hrOnly,
                          both: hrv - hrvOnly, older: older)
            guard s.isPossible else { continue }
            tried += 1
            let says = s.says, groups = s.groups
            var open = Set(groups.indices.filter { (1...4).contains(groups[$0]) })
            search: for a in steps { for b in steps { for c in steps { for d in steps {
                if open.isEmpty { break search }
                var other = s
                other.sleepOnly += a
                other.hrvOnly += b
                other.hrOnly += c
                other.both += d
                other.none -= a + b + c + d
                guard other.isPossible, other.says == says else { continue }
                let theirs = other.groups
                open = open.filter { theirs[$0] == groups[$0] }
            } } } }
            if !open.isEmpty { exposed.append(s) }
        } } } }
        #expect(tried > 400 && exposed.isEmpty, "\(exposed.prefix(3))")
    }

    /// Percentages of readings next to the grouped counts they are related to.
    @Test func percentagesDontRevealSmallCounts() {
        struct Says: Hashable { var groups: [Range]; var leftOut: Int? }
        var seen: [Says: (low: [Int], high: [Int])] = [:]
        for a in 0...44 { for b in 0...14 { for c in 0...9 { for leftOut in 0...60 {
            let usable = a + b + c, counts = [a, b, c, leftOut]
            let groups = [a, b, c].map { Range($0) }
            let says = Says(groups: groups, leftOut: AuditEngine.sharedPercent(
                Proportion(leftOut, of: usable + leftOut), beside: groups, days: 10))
            if var x = seen[says] {
                for (i, n) in counts.enumerated() { x.low[i] = min(x.low[i], n); x.high[i] = max(x.high[i], n) }
                seen[says] = x
            } else {
                seen[says] = (counts, counts)
            }
        } } } }
        // Beside the end of the search, a count looks fixed only because larger ones weren't tried.
        let exposed = seen.filter { $1.high[0] < 40 && $1.high[3] < 50 }.filter { zip($1.low, $1.high).contains { $0 == $1 && (1...4).contains($0) } }
        #expect(exposed.isEmpty, "\(exposed.prefix(3))")
    }

    // MARK: Same results as the audit

    /// One entry per night, oldest first. Every night has sleep; the values are made up.
    static func history(hrv: [Bool], breathing: [Bool]? = nil) -> HealthSnapshot {
        let end = at("2026-06-01 00:00")
        var s = HealthSnapshot(windowStart: end.addingTimeInterval(-Double(hrv.count) * 86400), windowEnd: end, defaultTimeZoneId: "UTC")
        for (i, hasHRV) in hrv.enumerated() {
            let midnight = s.windowStart.addingTimeInterval(Double(i) * 86400)
            s.sleep.append(night(midnight.addingTimeInterval(3600), midnight.addingTimeInterval(8 * 3600)))
            s.quantities.append(q(.heartRate, 55, midnight.addingTimeInterval(3 * 3600)))
            if breathing?[i] ?? true { s.quantities.append(q(.respiratoryRate, 14, midnight.addingTimeInterval(3 * 3600))) }
            s.quantities.append(q(.stepCount, 10, midnight.addingTimeInterval(12 * 3600)))
            if hasHRV { s.quantities.append(q(.hrvSDNN, 40 + Double(i % 7), midnight.addingTimeInterval(4 * 3600))) }
        }
        return s
    }

    /// `older` for the four nights the summary leaves out, then `with` nights that have HRV.
    static func shortened(_ nights: Int, older: Bool, with: Int) -> [Bool] {
        let rest = nights - 4
        return Array(repeating: older, count: 4) + (0..<rest).map { ($0 + 1) * with / rest > $0 * with / rest }
    }

    /// Leaving out the oldest nights moves each of these across its limit.
    @Test(arguments: [
        (89, false, 60, Feature.overnightRecovery, FeasibilityRow.Verdict.defer), // 60 of 89, but 60 of 85 would pass
        (89, true, 59, .overnightRecovery, .go),                                 // 63 of 89, but 59 of 85 would not
        (89, true, 58, .longTermTrend, .go),                                     // 62 nights, but only 58 are counted
        (79, false, 46, .overnightMultiSignal, .defer),                          // 46 of 79, but 46 of 75 would pass
    ])
    func leavingOutNightsNeverChangesAResult(nights: Int, older: Bool, with: Int, feature: Feature, verdict: FeasibilityRow.Verdict) throws {
        let d = PreparedData(snapshot: Self.history(hrv: Self.shortened(nights, older: older, with: with)))
        let r = AuditEngine.run(d), s = AuditEngine.calibration(d, report: r).shared(includingVariation: false)
        #expect(r.nights.possibleNights == nights && s.nights!.total == nights - 4)
        #expect(r.feasibility.first { $0.feature == feature }!.verdict == verdict)
        #expect(s.feasibility.first { $0.feature == feature }!.verdict == nil)
        // The preview, the document and the file say the same.
        let row = s.sections(.english).flatMap(\.rows).first { $0.label == feature.title(.english) }!
        #expect(row.value.hasPrefix("Hidden") && s.markdown(.english).contains("- \(row.label): \(row.value)"))
        #expect(try JSONDecoder().decode(CalibrationSummary.self, from: s.jsonData()) == s)
    }

    /// Two histories that the published counts can't tell apart, but the audit can.
    struct Pair: CustomTestStringConvertible {
        var testDescription: String
        var a, b: HealthSnapshot
        var feature: Feature? // nil for overnight maturity
        var lostInB: [MetricType] = []

        /// `total` nights with HRV, `recent` of them in the last 90. The first night always has it.
        static func hrv(_ nights: Int, total: Int, recent: Int) -> [Bool] {
            let earlier = nights - 90
            return (0..<earlier).map { $0 < total - recent } + (0..<90).map { $0 < recent }
        }
    }

    static let pairs: [Pair] = [
        Pair(testDescription: "180 nights, 59 or 60 recent, trend",
             a: history(hrv: Pair.hrv(180, total: 62, recent: 59)), b: history(hrv: Pair.hrv(180, total: 62, recent: 60)), feature: .longTermTrend),
        Pair(testDescription: "180 nights, 59 or 60 recent, maturity",
             a: history(hrv: Pair.hrv(180, total: 62, recent: 59)), b: history(hrv: Pair.hrv(180, total: 62, recent: 60)), feature: nil),
        Pair(testDescription: "365 nights, 29 or 30 recent, maturity",
             a: history(hrv: Pair.hrv(365, total: 200, recent: 29)), b: history(hrv: Pair.hrv(365, total: 200, recent: 30)), feature: nil),
        Pair(testDescription: "365 nights, 6 or 7 recent, maturity",
             a: history(hrv: Pair.hrv(365, total: 100, recent: 6)), b: history(hrv: Pair.hrv(365, total: 100, recent: 7)), feature: nil),
        Pair(testDescription: "90 nights, 53 or 54 with a third signal",
             a: history(hrv: (0..<90).map { $0 < 55 }, breathing: (0..<90).map { $0 < 53 }),
             b: history(hrv: (0..<90).map { $0 < 55 }, breathing: (0..<90).map { $0 < 54 }), feature: .overnightMultiSignal),
        Pair(testDescription: "heart rate never recorded, or lost",
             a: history(hrv: Array(repeating: true, count: 90)).removing([.heartRate]),
             b: history(hrv: Array(repeating: true, count: 90)).removing([.heartRate]), feature: .overnightRecovery, lostInB: [.heartRate]),
    ]

    @Test(arguments: pairs) func aResultThePublishedCountsCantConfirmIsHidden(pair: Pair) throws {
        func run(_ s: HealthSnapshot, _ lost: [MetricType]) -> (audit: String, summary: CalibrationSummary) {
            let d = PreparedData(snapshot: s), r = AuditEngine.run(d, noLongerReadable: lost)
            let audit = pair.feature.map { f in r.feasibility.first { $0.feature == f }!.verdict.rawValue }
                ?? r.maturity.first { $0.context == .overnightSleep }!.tier.label
            return (audit, AuditEngine.calibration(d, report: r).shared(includingVariation: false))
        }
        let a = run(pair.a, []), b = run(pair.b, pair.lostInB)
        #expect(a.audit != b.audit && a.summary.nights == b.summary.nights && a.summary.nights != nil)
        for s in [a.summary, b.summary] {
            let file = try JSONDecoder().decode(CalibrationSummary.self, from: s.jsonData())
            #expect(file == s)
            guard let feature = pair.feature else {
                #expect(file.situations.first { $0.context == .overnightSleep }!.maturity == nil)
                continue
            }
            #expect(file.feasibility.first { $0.feature == feature }!.verdict == nil)
            let row = s.sections(.english).flatMap(\.rows).first { $0.label == feature.title(.english) }!
            #expect(row.value.hasPrefix("Hidden") && s.markdown(.english).contains("- \(row.label): \(row.value)"))
        }
    }

    /// Every possible number of nights with HRV, and every way to spread them over the last 90 nights and before.
    @Test(arguments: [(84, 84), (88, 88), (88, 90), (90, 90), (91, 91), (94, 180), (178, 180), (180, 180), (270, 365), (364, 365), (365, 365), (366, 366)])
    func whatIsShownFitsEveryHistoryBehindTheSameCounts(nights: Int, days: Int) {
        struct Results: Hashable { var trend: Bool; var maturity: MaturityTier }
        // The reader sees the period and the total, not how many of the oldest nights were left out.
        let total = nights / 5 * 5, mostOlder = min(4, days - total)
        var seen: [NightDisclosure: Set<Results>] = [:]
        for older in 0...mostOlder { for hrv in 0...(total + older) {
            let earlier = max(0, total + older - 90)
            for recent in max(0, hrv - earlier)...min(hrv, total + older, 90) {
                let results = Results(trend: recent >= 60, maturity: .overnight(cumulativeNights: hrv, nightsInLast90Days: recent))
                for left in 0...older where (0...total).contains(hrv - left) {
                    let c = hrv - left
                    let says = NightDisclosure(counted: .init(total: total, sleep: total, hrv: c, heartRate: total, both: c), olderUpTo: mostOlder)
                    seen[says, default: []].insert(results)
                }
            }
        } }
        var shown = 0
        for (says, results) in seen {
            if says.showsTrend { shown += 1; #expect(Set(results.map(\.trend)).count == 1) }
            if says.showsMaturity { shown += 1; #expect(Set(results.map(\.maturity)).count == 1) }
        }
        #expect(shown > 0)
    }

    /// A 90-day report where the watch was first worn 85 to 89 nights ago shows 85 nights each time.
    /// Which results are hidden must not tell how many nights were left out.
    @Test(arguments: [50, 51, 55, 59, 60, 64, 67, 80, 85])
    func whatIsHiddenDoesntTellHowManyNightsWereLeftOut(withHRV: Int) {
        var hidden: Set<[Bool]> = [], nights: Set<CalibrationSummary.Nights> = []
        for possible in 85...89 {
            var s = Self.history(hrv: (0..<possible).map { $0 >= possible - withHRV })
            s.windowStart = s.windowEnd.addingTimeInterval(-90 * 86400)
            let d = PreparedData(snapshot: s), r = AuditEngine.run(d)
            let c = AuditEngine.calibration(d, report: r).shared(includingVariation: false)
            #expect(r.nights.possibleNights == possible && c.nights?.total == 85 && c.windowDays == 90)
            nights.insert(c.nights!)
            hidden.insert(c.feasibility.map { $0.verdict == nil } + c.situations.map { $0.maturity == nil })
        }
        #expect(nights.count == 1 && hidden.count == 1)
    }

    @Test func everyShownResultIsTheAuditsOwn() {
        var random = SyntheticData.Random(state: 7), shown = 0
        for nights in 56...95 {
            let share = random.uniform(0.5, 1)
            let d = PreparedData(snapshot: Self.history(hrv: (0..<nights).map { $0 == 0 || random.unit() < share }))
            let r = AuditEngine.run(d), s = AuditEngine.calibration(d, report: r).shared(includingVariation: false)
            for (a, b) in zip(s.feasibility, r.feasibility) where a.verdict != nil {
                #expect(a.verdict == b.verdict, "\(nights) \(a.feature)")
                shown += 1
            }
            if let tier = s.situations.first(where: { $0.context == .overnightSleep })!.maturity {
                #expect(tier == r.maturity.first { $0.context == .overnightSleep }!.tier.label)
            }
        }
        #expect(shown > 80)
    }

    // MARK: Enough different days

    /// 12 nights and days, with `readings` spread over the first `days` of them.
    static func readings(_ readings: Int, over days: Int, asleep: Bool) -> CalibrationSummary {
        var s = history(hrv: Array(repeating: false, count: 12))
        for i in 0..<readings {
            let start = s.windowStart.addingTimeInterval(Double(i % days) * 86400 + (asleep ? 1.5 : 8.1) * 3600)
            s.quantities.append(q(.hrvSDNN, 40, start.addingTimeInterval(Double(i / days) * 600)))
        }
        return calibration(s).shared(includingVariation: true)
    }

    @Test func aFewBusyDaysAreNotEnough() {
        let oneNight = Self.readings(35, over: 1, asleep: true)
        #expect(oneNight.gapsAsleep == nil && oneNight.leftOutPercent == nil && oneNight.hrvReadingsPerDay == nil)
        let twoDays = Self.readings(60, over: 2, asleep: false)
        #expect(twoDays.gapsAwake == nil && twoDays.leftOutPercent == nil && twoDays.restingHeartRatePercent == nil)
        #expect(Self.readings(36, over: 9, asleep: true).gapsAsleep == nil)
        #expect(Self.readings(36, over: 9, asleep: false).gapsAwake == nil)

        #expect(Self.readings(40, over: 10, asleep: true).gapsAsleep?.p50 == 10)
        let tenDays = Self.readings(40, over: 10, asleep: false)
        #expect(tenDays.gapsAwake?.p50 == 10 && tenDays.leftOutPercent == 0 && tenDays.restingHeartRatePercent != nil)
    }

    @Test func missedNightsAreNeverPaired() {
        let everyOther = Self.calibration(Self.history(hrv: (0..<90).map { $0 % 2 == 0 }))
        #expect(!everyOther.hasVariation)
        // Pairs may come from several stretches: three nights on, one off.
        #expect(Self.calibration(Self.history(hrv: (0..<90).map { $0 % 4 != 3 })).hasVariation)
    }

    // MARK: Contents

    @Test func onlyTheListedFieldsAreShared() throws {
        func paths(_ x: Any, _ prefix: String = "") -> Set<String> {
            if let d = x as? [String: Any] {
                return d.reduce(into: []) { $0.formUnion(paths($1.value, prefix + "." + $1.key)) }
            }
            if let a = x as? [Any] { return a.reduce(into: []) { $0.formUnion(paths($1, prefix)) } }
            return [String(prefix.dropFirst())]
        }
        func fields(_ s: CalibrationSummary) throws -> Set<String> { paths(try JSONSerialization.jsonObject(with: s.jsonData())) }
        func range(_ name: String) -> [String] { [name + ".low", name + ".high"] }
        func gaps(_ name: String) -> [String] { ["p50", "p75", "p90", "p95"].map { name + "." + $0 } }
        let allowed = Set(["schemaVersion", "windowDays", "nights.total", "hrvReadingsPerDay", "hrvReadingsPerNight",
                           "coverage.minutes", "coverage.allPercent", "coverage.usablePercent",
                           "situations.context", "situations.maturity", "restingHeartRatePercent", "leftOutPercent",
                           "feasibility.feature", "feasibility.verdict"]
            + ["withSleep", "withHRV", "withSleepingHeartRate", "withBoth"].flatMap { range("nights." + $0) }
            + range("situations.observations") + gaps("gapsAwake") + gaps("gapsAsleep"))
        #expect(try fields(Self.full.shared(includingVariation: false)) == allowed)
        #expect(try fields(Self.full.shared(includingVariation: true)) == allowed.union(["variation.spread", "variation.linkage"]))
    }

    @Test func namesNoDateDeviceOrPlace() throws {
        let s = SyntheticData.snapshot(days: 90, endingAt: at("2026-06-01 00:00", "Asia/Shanghai"), timeZoneId: "Asia/Shanghai")
        let c = Self.calibration(s).shared(includingVariation: true)
        let texts = [c.markdown(.english), c.markdown(.chinese), String(decoding: try c.jsonData(), as: UTF8.self)]
        for text in texts {
            for word in ["2026", "Shanghai", "Watch", "iPhone", "com.apple", "11.5", "26.0", " ms", "bpm"] {
                #expect(!text.contains(word), "\(word)")
            }
            #expect(text.range(of: #"\d{1,2}:\d{2}\b"#, options: .regularExpression) == nil)
        }
    }

    @Test func variationIsSharedOnlyWhenAskedFor() {
        let plain = Self.full.shared(includingVariation: false), more = Self.full.shared(includingVariation: true)
        #expect(Self.full.hasVariation && plain.variation == nil && more.variation != nil)
        #expect(!plain.markdown(.english).contains("Spread") && more.markdown(.english).contains("Spread"))
        // The generator gives a night-level spread near 0.18 and unrelated nights.
        #expect((0.1...0.3).contains(more.variation!.spread) && abs(more.variation!.linkage) < 0.35)
        #expect(!Self.calibration(SyntheticData.snapshot(days: 30, endingAt: at("2026-06-01 00:00"))).hasVariation)
    }

    @Test func linkageMatchesAKnownAnswer() {
        #expect(abs(Stats.correlation([(1, 2), (2, 1), (3, 4), (4, 3)])! - 0.6) < 1e-12)
        #expect(Stats.correlation([(1, 1), (1, 2)]) == nil && Stats.correlation([]) == nil)
    }

    @Test func matchesTheAudit() {
        let d = PreparedData(snapshot: SyntheticData.snapshot(days: 90, endingAt: at("2026-06-01 00:00")))
        let r = AuditEngine.run(d), s = AuditEngine.calibration(d, report: r).shared(includingVariation: false)
        #expect(s.nights!.total == r.nights.possibleNights / 5 * 5)
        #expect((s.nights!.withHRV.low - 4...s.nights!.withHRV.high).contains(r.nights.nightsWithHRV))
        #expect(s.coverage.map(\.minutes) == [15, 30, 60, 120, 180])
        #expect(s.coverage.map(\.usablePercent) == r.coverage.rows.map { Int(($0.effective! * 100).rounded()) })
        for (a, b) in zip(s.feasibility, r.feasibility) where a.verdict != nil { #expect(a.verdict == b.verdict, "\(a.feature)") }
        #expect(s.feasibility.last?.verdict == .notViable)
    }

    @Test func missingTypesLowerTheResultHereToo() {
        let s = SyntheticData.snapshot(days: 90, endingAt: at("2026-06-01 00:00")).removing([.heartRate])
        let c = Self.calibration(s, noLongerReadable: [.heartRate]).shared(includingVariation: false)
        #expect(c.nights!.withBoth == Range(0, of: c.nights!.total))
        #expect(c.feasibility.first { $0.feature == .intradayLoad }!.verdict == .defer)
    }

    @Test func tooLittleDataIsHidden() throws {
        let week = Self.calibration(SyntheticData.snapshot(days: 7, endingAt: at("2026-06-01 00:00")))
        for c in [Self.empty, week] {
            let s = c.shared(includingVariation: true)
            #expect(s.nights == nil && s.variation == nil && s.coverage.isEmpty)
            #expect(s.hrvReadingsPerDay == nil && s.hrvReadingsPerNight == nil)
            #expect(s.feasibility.first { $0.feature == .overnightRecovery }!.verdict == nil)
            #expect(s.markdown(.english).contains("Hidden, too little data"))
        }
        #expect(Self.empty.shared(includingVariation: false).gapsAwake == nil)
    }

    @Test func sameInputGivesTheSameFile() throws {
        var s = SyntheticData.snapshot(days: 90, endingAt: at("2026-06-01 00:00"))
        s.quantities.reverse()
        s.sleep.reverse()
        #expect(try Self.calibration(s).shared(includingVariation: true).jsonData()
            == Self.full.shared(includingVariation: true).jsonData())
    }
}
