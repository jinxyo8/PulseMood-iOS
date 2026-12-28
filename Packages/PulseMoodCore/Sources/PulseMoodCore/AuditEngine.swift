import Foundation

/// Runs the data audit over a frozen snapshot. Pure: no clock, no I/O, no randomness.
public enum AuditEngine {
    static let freshnessCutoffs = [15, 30, 60, 120, 180]

    /// `noLongerReadable` comes from `SavedAudit`; one snapshot can't tell what an earlier one had.
    public static func run(_ snapshot: HealthSnapshot, parameters: AuditParameters = .init(),
                           noLongerReadable: [MetricType] = []) -> AuditReport {
        run(PreparedData(snapshot: snapshot, parameters: parameters), noLongerReadable: noLongerReadable)
    }

    public static func run(_ d: PreparedData, noLongerReadable: [MetricType] = []) -> AuditReport {
        let first = d.zones.day(d.snapshot.windowStart)
        let last = max(first, d.zones.day(d.snapshot.windowEnd.addingTimeInterval(-1)))
        let nightly = nightlyValues(d)
        let nights = nightSummary(d, nightly: nightly, first: first, last: last)
        let cadence = cadence(d, first: first, last: last)
        let impact = workoutImpact(d)
        let coordinates = compareCoordinates(d)
        let coverage = coverage(d, first: first, last: last)
        let maturity = maturity(d, nightly: nightly, last: last, dayCount: last.number - first.number + 1)
        let metrics = MetricType.allCases.map { availability(d, $0, first: first, last: last) }
        let feasibility = downgrade(feasibility(nights: nights, nightly: nightly, coverage: coverage, last: last),
                                    readable: Set(metrics.filter(\.hasData).map(\.metric)),
                                    noLongerReadable: Set(noLongerReadable))
        let daytime = d.hrv.filter { !$0.isAsleep }

        return AuditReport(
            parameters: d.parameters, timeZoneId: d.snapshot.defaultTimeZoneId,
            firstDay: first.description, lastDay: last.description, dayCount: last.number - first.number + 1,
            noLongerReadable: noLongerReadable,
            availability: metrics,
            sources: sources(d),
            deviceEvents: DeviceEnvironmentRecord.detect(in: d.snapshot.quantities),
            nights: nights, cadence: cadence,
            hourly: hourly(d, last: last),
            workoutImpact: impact,
            distributions: distributions(d, first: first),
            coordinates: coordinates,
            sedentaryOverlap: Proportion(daytime.filter { $0.sedentaryHR != nil }.count, of: daytime.count),
            coverage: coverage, maturity: maturity, feasibility: feasibility,
            recommendation: ParameterRecommendation(
                highFreshMinutes: d.parameters.highFreshMinutes,
                mediumFreshMinutes: d.parameters.mediumFreshMinutes,
                staleMinutes: d.parameters.staleMinutes,
                observedAwakeIntervals: cadence.intervalMinutesAwake,
                workoutExclusionMinutes: impact.recommendedExclusionMinutes,
                primaryCoordinate: coordinates.best ?? .localClock,
                sparseContexts: maturity.filter { !$0.reachesL3In60Days }.map(\.context),
                enabledFeatures: feasibility.filter { $0.verdict == .go || $0.verdict == .partial }.map(\.feature)))
    }

    // MARK: Availability

    static func availability(_ d: PreparedData, _ metric: MetricType, first: LocalDay, last: LocalDay) -> MetricAvailability {
        let days: [LocalDay]
        switch metric {
        case .sleepAnalysis: days = d.sleepSegments.filter { $0.stage.isAsleep }.map { d.zones.day($0.end) }
        // One reading per night, which belongs to the morning it ends on.
        case .wristTemperature: days = (d.quantities[metric] ?? []).map { d.zones.day($0.end) }
        case .workouts: days = d.snapshot.workouts.map { d.zones.day($0.start) }
        case .mindfulSession: days = d.snapshot.mindful.map { d.zones.day($0.start) }
        default: days = (d.quantities[metric] ?? []).map { d.zones.day($0.start) }
        }
        let inWindow = days.filter { $0 >= first && $0 <= last }
        let covered = Set(inWindow)
        let limit = d.snapshot.readableFrom[metric].map { d.zones.day($0) } ?? first
        let outside = min(max(0, limit.number - first.number), last.number - first.number + 1)

        guard let firstSample = covered.min(), let lastSample = covered.max() else {
            return MetricAvailability(metric: metric, daysOutsideReadableRange: outside, daysBeforeFirstRecord: 0,
                                      daysInRange: 0, coveredDays: 0)
        }
        let range = last.number - firstSample.number + 1
        return MetricAvailability(
            metric: metric, firstSampleDay: firstSample.description, lastSampleDay: lastSample.description,
            daysOutsideReadableRange: outside,
            daysBeforeFirstRecord: max(0, firstSample.number - first.number - outside),
            daysInRange: range, coveredDays: covered.count,
            // Sleep is a set of stages, so a per-day record count would mean nothing.
            samplesPerDay: metric == .sleepAnalysis ? nil : Double(inWindow.count) / Double(range),
            missingDayRate: metric.isEventBased ? nil : 1 - Double(covered.count) / Double(range))
    }

    static func sources(_ d: PreparedData) -> [SourceSummary] {
        struct Tally { var source: SampleSource, versions: Set<String>, first: Date, last: Date, count: Int }
        var tallies: [String: Tally] = [:]
        func add(_ s: SampleSource, _ start: Date) {
            var t = tallies[s.key] ?? Tally(source: s, versions: [], first: start, last: start, count: 0)
            if !s.osVersion.isEmpty { t.versions.insert(s.osVersion) }
            t.first = min(t.first, start)
            t.last = max(t.last, start)
            t.count += 1
            tallies[s.key] = t
        }
        d.snapshot.quantities.forEach { add($0.source, $0.start) }
        d.snapshot.sleep.forEach { add($0.source, $0.start) }
        d.snapshot.workouts.forEach { add($0.source, $0.start) }
        d.snapshot.mindful.forEach { add($0.source, $0.start) }
        return tallies.values.sorted { d.priority.precedes($0.source, $1.source) }.map {
            SourceSummary(bundleId: $0.source.bundleId, deviceModel: $0.source.deviceModel,
                          osVersions: $0.versions.sorted { $0.compare($1, options: .numeric) == .orderedAscending },
                          isPrimaryWatch: $0.source.key == d.priority.primaryWatchKey,
                          firstDay: d.zones.day($0.first).description, lastDay: d.zones.day($0.last).description,
                          sampleCount: $0.count)
        }
    }

    // MARK: Nights

    struct Night {
        var day: LocalDay
        var hrvCount: Int
        /// One value per night, however many samples it had.
        var medianSDNN: Double?
        var sleepHR: Double?
        var hasTemperature: Bool
        var hasRespiration: Bool
    }

    static func nightlyValues(_ d: PreparedData) -> [Night] {
        var byNight: [LocalDay: [Double]] = [:]
        for h in d.hrv where h.isAsleep && h.isValid { byNight[h.day, default: []].append(h.sdnn) }
        func hasOverlap(_ metric: MetricType, _ s: SleepSession) -> Bool {
            (d.quantities[metric] ?? []).contains { $0.start < s.wake && max($0.end, $0.start.addingTimeInterval(1)) > s.onset }
        }
        return d.sleep.main.map { s in
            let hr = s.confirmedStages.spans.flatMap { d.sedentary.heartRates(from: $0.start, to: $0.end) }
            let values = byNight[s.wakeDate] ?? []
            return Night(day: s.wakeDate, hrvCount: values.count, medianSDNN: Stats.median(values),
                         sleepHR: Stats.median(hr), hasTemperature: hasOverlap(.wristTemperature, s),
                         hasRespiration: hasOverlap(.respiratoryRate, s))
        }
    }

    static func nightSummary(_ d: PreparedData, nightly: [Night], first: LocalDay, last: LocalDay) -> NightSummary {
        let nights = nightly.filter { $0.day >= first && $0.day <= last }
        // Nights before the watch was ever used are not missed nights.
        let start = [nights.first?.day, d.hrv.first.map { d.zones.day($0.time) }].compactMap { $0 }.min()
        let counts = nights.map { Double($0.hrvCount) }
        let withHRV = nights.filter { $0.hrvCount > 0 }
        return NightSummary(
            possibleNights: start.map { last.number - max($0, first).number + 1 } ?? 0,
            nightsWithSleep: nights.count, nightsWithHRV: withHRV.count,
            nightsWithHRVAndHR: withHRV.filter { $0.sleepHR != nil }.count,
            // Three of four signals are needed, so either temperature or respiration completes the set.
            nightsWithMultiSignal: withHRV.filter { $0.sleepHR != nil && ($0.hasTemperature || $0.hasRespiration) }.count,
            hrvPerNightMedian: Stats.median(counts), hrvPerNightP10: Stats.quantile(counts, 0.1),
            hrvPerNightP90: Stats.quantile(counts, 0.9),
            longSleepsOutsideWakeWindow: d.sleep.longSleepsOutsideWakeWindow)
    }

    // MARK: Sampling

    struct HRVGap {
        var minutes: Double
        var day: LocalDay
    }

    /// Minutes between neighbouring HRV readings.
    static func hrvGaps(_ d: PreparedData) -> (all: [Double], awake: [HRVGap], asleep: [HRVGap]) {
        var all: [Double] = [], awake: [HRVGap] = [], asleep: [HRVGap] = []
        for (a, b) in zip(d.hrv, d.hrv.dropFirst()) {
            let minutes = b.time.timeIntervalSince(a.time) / 60
            all.append(minutes)
            // Only pairs inside one night, or one waking day, describe that state's cadence.
            if a.isAsleep, b.isAsleep, a.day == b.day { asleep.append(.init(minutes: minutes, day: a.day)) }
            if !a.isAsleep, !b.isAsleep, a.day == b.day { awake.append(.init(minutes: minutes, day: a.day)) }
        }
        return (all, awake, asleep)
    }

    static func cadence(_ d: PreparedData, first: LocalDay, last: LocalDay) -> Cadence {
        let times = d.hrv.map(\.time)
        let (all, awake, asleep) = hrvGaps(d)
        var perDay: [LocalDay: Int] = [:]
        for t in times { perDay[d.zones.day(t), default: 0] += 1 }
        var daily: [Double] = []
        if let start = times.first.map({ max(first, d.zones.day($0)) }), start <= last {
            daily = (start.number...last.number).map { Double(perDay[LocalDay(number: $0)] ?? 0) }
        }

        func longestGap(_ sets: [IntervalSet]) -> Double? {
            sets.flatMap(\.spans).map { span -> Double in
                var previous = span.start, longest = 0.0
                var i = times.partitionIndex { $0 >= span.start }
                while i < times.count, times[i] < span.end {
                    longest = max(longest, times[i].timeIntervalSince(previous))
                    previous = times[i]
                    i += 1
                }
                return max(longest, span.end.timeIntervalSince(previous)) / 60
            }.max()
        }
        return Cadence(
            samplesPerDay: .init(daily), intervalMinutesAll: .init(all), intervalMinutesAwake: .init(awake.map(\.minutes)),
            intervalMinutesAsleep: .init(asleep.map(\.minutes)), longestAwakeGapMinutes: longestGap(d.sleep.wakingDays().map(\.waking)),
            longestAsleepGapMinutes: longestGap(d.sleep.main.map { IntervalSet([.init($0.onset, $0.wake)]) }))
    }

    static func hourly(_ d: PreparedData, last: LocalDay) -> [HourlyProbability] {
        guard let start = d.hrv.first.map({ d.zones.day($0.time) }), start <= last else {
            return (0..<24).map { .init(hour: $0, probability: nil) }
        }
        var days = Array(repeating: Set<LocalDay>(), count: 24)
        for h in d.hrv where h.isValid { days[min(23, Int(h.clockHour))].insert(d.zones.day(h.time)) }
        let total = Double(last.number - start.number + 1)
        return days.enumerated().map { .init(hour: $0.offset, probability: Double($0.element.count) / total) }
    }

    // MARK: Workouts

    static func workoutImpact(_ d: PreparedData) -> WorkoutImpact {
        let daytime = d.hrv.filter { !$0.isAsleep }
        func within(_ m: Double) -> Proportion {
            Proportion(daytime.filter { ($0.minutesSinceWorkout ?? .infinity) < m }.count, of: daytime.count)
        }
        let usable = daytime.filter { h in
            h.flags.isSubset(of: [.postWorkoutWindow]) && h.sdnn > 0
        }
        // "Rested" means at least four hours after any workout.
        let rested = Stats.median(usable.filter { ($0.minutesSinceWorkout ?? .infinity) >= 240 }.map(\.lnSDNN))
        let recovering = usable.compactMap { h -> (x: Double, y: Double)? in
            guard let m = h.minutesSinceWorkout, m > 0, m < 240, let rested else { return nil }
            return (m, h.lnSDNN - rested)
        }
        let edges = [0, 15, 30, 45, 60, 90, 120, 180, 240]
        let curve = zip(edges, edges.dropFirst()).map { lo, hi in
            let bin = recovering.filter { $0.x >= Double(lo) && $0.x < Double(hi) }.map(\.y)
            return WorkoutImpact.CurvePoint(fromMinute: lo, toMinute: hi, sampleCount: bin.count,
                                            relativeChange: Stats.median(bin).map { exp($0) - 1 })
        }
        let tau = fitRecovery(recovering)
        // 90% recovered, kept inside the 60–90 minutes the rules allow.
        let personal = tau.map { min(90, max(60, ($0 * log(10)).rounded())) }
        return WorkoutImpact(
            daytimeSamples: daytime.count, within30: within(30), within60: within(60), within90: within(90),
            curve: curve, fittedTimeConstantMinutes: tau,
            recommendedExclusionMinutes: personal ?? AuditParameters().workoutExclusionMinutes,
            isPersonalized: personal != nil)
    }

    /// Least-squares fit of y = a - b·exp(-t/τ) with b > 0, scanning τ.
    /// Nil with fewer than 20 points, none early enough, or no recovery visible.
    static func fitRecovery(_ points: [(x: Double, y: Double)]) -> Double? {
        guard points.count >= 20, points.filter({ $0.x < 60 }).count >= 8 else { return nil }
        let n = Double(points.count)
        let my = points.reduce(0) { $0 + $1.y } / n
        let total = points.reduce(0) { $0 + ($1.y - my) * ($1.y - my) }
        var best: (tau: Double, error: Double)?
        for tau in stride(from: 5.0, through: 120, by: 1) {
            let e = points.map { exp(-$0.x / tau) }
            let me = e.reduce(0, +) / n
            var see = 0.0, sey = 0.0
            for (p, v) in zip(points, e) { see += (v - me) * (v - me); sey += (v - me) * (p.y - my) }
            guard see > 1e-12 else { continue }
            let slope = sey / see
            guard slope < 0 else { continue }
            let error = total - slope * sey
            if error < best?.error ?? .infinity { best = (tau, error) }
        }
        // Require the curve to explain something, or noise would pick the window.
        guard let best, total > 0, 1 - best.error / total >= 0.1 else { return nil }
        return best.tau
    }

    // MARK: Distributions and time coordinates

    static func distributions(_ d: PreparedData, first: LocalDay) -> [ContextDistribution] {
        ContextBucket.allCases.map { context in
            // Suspect spikes stay in, since their frequency is what is being measured.
            let members = d.hrv.filter {
                $0.context == context && $0.sdnn >= d.parameters.minSDNN && $0.sdnn <= d.parameters.maxSDNN
                    && !$0.flags.contains(.activeBreathing) && !$0.flags.contains(.potentialConfounder)
            }
            let raw = members.map(\.sdnn), ln = members.map(\.lnSDNN)
            let scale = RobustScale(ln, fallback: d.parameters.dispersionFallback)
            let blocks = Dictionary(grouping: members) { ($0.day.number - first.number) / 30 }
            return ContextDistribution(
                context: context, sampleCount: members.count, medianMs: Stats.median(raw), medianLn: Stats.median(ln),
                madLn: Stats.mad(ln), rawSkewness: Stats.skewness(raw), lnSkewness: Stats.skewness(ln),
                rawExcessKurtosis: Stats.excessKurtosis(raw), lnExcessKurtosis: Stats.excessKurtosis(ln),
                upperTailOutliers: Proportion(scale.map { s in ln.filter { s.z($0) > d.parameters.upperSpikeZ }.count } ?? 0,
                                              of: scale == nil ? 0 : ln.count),
                madByBlock: blocks.keys.sorted().compactMap { k in
                    let v = blocks[k]!.map(\.lnSDNN)
                    return v.count >= 10 ? Stats.mad(v) : nil
                })
        }
    }

    static func compareCoordinates(_ d: PreparedData) -> CoordinateComparison {
        // The same samples for all three, or the comparison would be unfair.
        let rows = d.hrv.compactMap { h -> (y: Double, clock: Double, wake: Double, onset: Double)? in
            guard h.isValid, let c = h.context, c != .overnightSleep,
                  let w = h.hoursSinceWake, let o = h.hoursSinceOnset else { return nil }
            return (h.lnSDNN, h.clockHour, w, o)
        }
        func pooled(_ coordinate: (Int) -> Double) -> Double? {
            let bins = Dictionary(grouping: rows.indices) { Int((coordinate($0) / 2).rounded(.down)) }
            let freedom = rows.count - bins.count
            guard freedom > 0 else { return nil }
            var ss = 0.0
            for key in bins.keys.sorted() {
                let y = bins[key]!.map { rows[$0].y }
                let m = Stats.mean(y)!
                ss += y.reduce(0) { $0 + ($1 - m) * ($1 - m) }
            }
            return ss / Double(freedom)
        }
        let entries: [CoordinateComparison.Entry] = [
            .init(coordinate: .localClock, pooledVariance: pooled { rows[$0].clock }),
            .init(coordinate: .sinceWake, pooledVariance: pooled { rows[$0].wake }),
            .init(coordinate: .sinceSleepOnset, pooledVariance: pooled { rows[$0].onset }),
        ]
        // Clock time stays the default unless another coordinate is clearly better;
        // a hair's difference is noise.
        var best: CoordinateComparison.Coordinate?
        if rows.count >= 60, let clock = entries[0].pooledVariance,
           let lowest = entries.filter({ $0.pooledVariance != nil }).min(by: { $0.pooledVariance! < $1.pooledVariance! }) {
            let gain = 1 - lowest.pooledVariance! / max(clock, .leastNonzeroMagnitude)
            if lowest.coordinate == .localClock || gain >= d.parameters.coordinateMinGain { best = lowest.coordinate }
        }
        return CoordinateComparison(sampleCount: rows.count, entries: entries, best: best)
    }

    // MARK: Coverage

    /// Coverage(τ) = |W ∩ ⋃[tᵢ, tᵢ+τ)| / |W|
    public static func coverage(waking: IntervalSet, sampleTimes: [Date], minutes: Double) -> Double? {
        guard waking.duration > 0 else { return nil }
        let fresh = IntervalSet(sampleTimes.map { .init($0, $0.addingTimeInterval(minutes * 60)) })
        return waking.intersection(fresh).duration / waking.duration
    }

    static func coverage(_ d: PreparedData, first: LocalDay, last: LocalDay) -> CoverageSummary {
        let days = d.sleep.wakingDays().filter { $0.day >= first && $0.day <= last }
        let waking = IntervalSet(days.flatMap(\.waking.spans))
        let reliable = Set(days.map(\.day))
        let raw = d.hrv.map(\.time), effective = d.hrv.filter(\.isValid).map(\.time)

        let sleeping = IntervalSet((d.sleep.main + d.sleep.other).flatMap(\.asleep.spans))
        // The window's last day has no following night yet, so it cannot be judged.
        let unreliable = (first.number..<max(first.number, last.number)).map(LocalDay.init(number:)).filter { !reliable.contains($0) }
        let unreliableTime = IntervalSet(unreliable.map {
            .init(d.zones.startOfDay($0), d.zones.startOfDay($0.advanced(by: 1)))
        }).subtracting(sleeping).subtracting(waking)

        let daytime = d.hrv.filter { !$0.isAsleep }
        return CoverageSummary(
            reliableDays: days.count, unreliableDays: unreliable.count, wakingHours: waking.duration / 3600,
            rows: freshnessCutoffs.map { m in
                .init(minutes: m, raw: coverage(waking: waking, sampleTimes: raw, minutes: Double(m)),
                      effective: coverage(waking: waking, sampleTimes: effective, minutes: Double(m)),
                      rawOnUnreliableDays: coverage(waking: unreliableTime, sampleTimes: raw, minutes: Double(m)))
            },
            removedByFilter: QualityFlag.allCases.map { f in
                .init(flag: f, count: daytime.filter { $0.flags.contains(f) }.count)
            })
    }

    // MARK: Maturity and the Go/No-Go gate

    static func maturity(_ d: PreparedData, nightly: [Night], last: LocalDay, dayCount: Int) -> [ContextMaturity] {
        ContextBucket.allCases.filter { $0 != .postWorkoutRecovery }.map { context in
            let days: Int, samples: Int, tier: MaturityTier
            if context == .overnightSleep {
                let valid = nightly.filter { $0.medianSDNN != nil }
                days = valid.count
                samples = days
                tier = .overnight(cumulativeNights: days, nightsInLast90Days: valid.filter { $0.day.number > last.number - 90 }.count)
            } else {
                let valid = d.hrv.filter { $0.context == context && $0.isValid }
                days = Set(valid.map(\.day)).count
                samples = valid.count
                tier = .daytime(days: days, samples: samples)
            }
            let scale = 60 / Double(dayCount)
            let projectedDays = Double(days) * scale, projectedSamples = Double(samples) * scale
            return ContextMaturity(
                context: context, validDays: days, validSamples: samples, tier: tier,
                reachesL3In60Days: projectedDays >= 30 && (context == .overnightSleep || projectedSamples >= 60))
        }
    }

    static func feasibility(nights: NightSummary, nightly: [Night], coverage: CoverageSummary, last: LocalDay) -> [FeasibilityRow] {
        func share(_ n: Int) -> Double? { Proportion(n, of: nights.possibleNights).fraction }
        func row(_ f: Feature, _ measured: Double?, _ threshold: Double,
                 below: FeasibilityRow.Verdict = .defer) -> FeasibilityRow {
            let passes = measured.map { $0 >= threshold } ?? false
            return FeasibilityRow(feature: f, verdict: passes ? .go : below, measured: measured, threshold: threshold)
        }
        let trendDays = nightly.filter { $0.medianSDNN != nil && $0.day.number > last.number - 90 && $0.day <= last }.count
        // Without temperature or respiration the rule falls back to HRV plus sleeping HR.
        let twoSignals = (share(nights.nightsWithHRVAndHR) ?? 0) >= 0.6
        return [
            row(.overnightRecovery, share(nights.nightsWithHRV), 0.7),
            row(.longTermTrend, Double(trendDays), 60),
            row(.overnightMultiSignal, share(nights.nightsWithMultiSignal), 0.6, below: twoSignals ? .partial : .defer),
            row(.intradayLoad, coverage.rows.first { $0.minutes == 120 }?.effective, 0.4),
            // Ruled out by design whatever the data says.
            FeasibilityRow(feature: .continuousStress, verdict: .notViable),
        ]
    }

    /// Lowers a verdict whose inputs aren't there. Without workouts, for example, no reading can be
    /// left out after exercise, so daytime coverage would look better than it is.
    static func downgrade(_ rows: [FeasibilityRow], readable: Set<MetricType>,
                          noLongerReadable: Set<MetricType>) -> [FeasibilityRow] {
        rows.map { row in
            // Without the needed types there is no result. The helpful ones only limit it, and only
            // when an earlier read had them: never having logged a workout is not a fault.
            let needed: [MetricType], helpful: [MetricType]
            switch row.feature {
            case .overnightRecovery: (needed, helpful) = ([.hrvSDNN, .sleepAnalysis], [.heartRate])
            case .longTermTrend: (needed, helpful) = ([.hrvSDNN, .sleepAnalysis], [])
            case .overnightMultiSignal:
                (needed, helpful) = ([.hrvSDNN, .heartRate, .sleepAnalysis], [.wristTemperature, .respiratoryRate])
            case .intradayLoad:
                (needed, helpful) = ([.hrvSDNN, .heartRate, .sleepAnalysis, .stepCount], [.workouts, .mindfulSession])
            case .continuousStress: return row
            }
            var row = row
            let absent = needed.filter { !readable.contains($0) }
            row.missingInputs = absent + helpful.filter(noLongerReadable.contains)
            if !absent.isEmpty {
                row.verdict = .defer
            } else if !row.missingInputs.isEmpty, row.verdict == .go {
                row.verdict = .partial
            }
            return row
        }
    }
}
