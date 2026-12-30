import Foundation

/// Everything the on-device record holds, read in one go.
public struct RecordHistory: Sendable {
    public var info: RecordInfo
    public var entries: [SampleLedger.Entry]
    public var tombstones: [SampleLedger.Tombstone]
    public var states: [MetricType: RecordState]
    public var settings: [SettingChange]

    public init(info: RecordInfo, entries: [SampleLedger.Entry], tombstones: [SampleLedger.Tombstone] = [],
                states: [MetricType: RecordState] = [:], settings: [SettingChange] = []) {
        self.info = info
        self.entries = entries
        self.tombstones = tombstones
        self.states = states
        self.settings = settings
    }

    static let used = Set(Signal.allCases.flatMap(\.inputs))

    /// Of a type that a value is made from, and still allowed to be read.
    func isUsable(_ r: HealthRecord) -> Bool { Self.used.contains(r.metric) && states[r.metric]?.allows(r.start) ?? true }
}

public enum Signal: String, CaseIterable, Codable, Sendable {
    case overnightHRV, sleepingHeartRate, restingHeartRate, sleepDuration, sleepRegularity

    public enum Unit: String, Sendable { case milliseconds = "ms", beatsPerMinute = "bpm", minutes = "min" }
    public var unit: Unit {
        switch self {
        case .overnightHRV: .milliseconds
        case .sleepingHeartRate, .restingHeartRate: .beatsPerMinute
        case .sleepDuration, .sleepRegularity: .minutes
        }
    }

    /// Its place in `allCases`, the order results are kept in.
    var position: Int {
        switch self {
        case .overnightHRV: 0
        case .sleepingHeartRate: 1
        case .restingHeartRate: 2
        case .sleepDuration: 3
        case .sleepRegularity: 4
        }
    }

    /// Types whose loss can change the value.
    public var inputs: [MetricType] {
        switch self {
        case .overnightHRV: [.sleepAnalysis, .hrvSDNN, .heartRate, .workouts, .mindfulSession]
        case .sleepingHeartRate: [.sleepAnalysis, .heartRate]
        case .restingHeartRate: [.restingHeartRate]
        case .sleepDuration, .sleepRegularity: [.sleepAnalysis]
        }
    }
}

public enum MissingReason: String, CaseIterable, Sendable {
    case noSleep = "no_sleep"
    /// There was sleep, but too little for a night.
    case sleepTooShort = "sleep_too_short"
    /// Long enough, but it ended outside 03:00 to 15:00.
    case sleepOutsideWindow = "sleep_outside_window"
    case noSleepStages = "no_sleep_stages"
    case noOvernightHRV = "no_overnight_hrv"
    case noSleepingHeartRate = "no_sleeping_heart_rate"
    case noRestingHeartRate = "no_resting_heart_rate"
    /// Nothing of a needed type can be read, or nothing had been recorded by then.
    case metricMissing = "metric_missing"
    /// Too few nights.
    case sparseWindow = "sparse_window"
}

/// Provisional, like every number here, until checked against real data.
public struct DailyParameters: Hashable, Sendable {
    public var algorithmVersion = "0.2.0"
    public var parameterVersion = "0.2.0-provisional"
    /// Shared with the audit: limits, 90 minutes after a workout, how sleep is grouped.
    public var audit = AuditParameters()
    public var lookBackDays = 90
    /// Both are needed before a high reading is judged against the user's own past.
    public var minReferenceReadings = 30
    public var minReferenceNights = 14
    public var regularityNights = 14
    public var minRegularityNights = 10

    public init() {}
}

/// One value for a night or a day, or the reason there is none.
public struct DailyValue: Hashable, Sendable {
    public var signal: Signal
    /// The day of waking up, for nights.
    public var day: LocalDay
    public var value: Double?
    public var missing: MissingReason?
    /// `incomplete_replay`: something it may depend on was deleted since, or can't be read now.
    public var isIncomplete: Bool
    /// Readings, sleep segments or nights that made the value, and those set aside. Duplicates count in neither.
    public var used: Int
    public var excluded: Int
    /// Keys of the sources the used readings came from.
    public var sources: [String]
    public var watch: Watch
    public var timeZoneId: String
    /// False when no record said so and the zone at the start of the record had to stand in.
    /// For regularity, true only if it is for every night that counts.
    public var isTimeZoneCertain: Bool
    /// Seconds from UTC when the night ended, or at midday without a night. Nil if the zone isn't certain.
    /// For regularity, that is the zone of the day itself, but only if the zones of all its nights are certain.
    public var utcOffset: Int?
    /// Whether the night has core, deep or REM sleep. Nil without a night, and for values that don't come from one.
    public var hasSleepStages: Bool?
    /// Sleeping heart rate only: how many quarters of the time in those stages hold a reading, 0 to 4.
    public var coveredQuarters: Int?

    public struct Watch: Hashable, Sendable {
        /// What the user had asked for by then. Nil: automatic.
        public var chosen: String?
        /// Nil when no watch had recorded anything.
        public var inUse: String?
        /// The sources disagree about when the night ended, and another watch was the main one by the later time.
        public var isAmbiguous = false
        public var isFallback: Bool { chosen != nil && chosen != inUse }
    }
}

/// One value per night or day for each signal. Calculated from the record every time and never stored,
/// so a deleted reading leaves nothing behind. Rules: docs/algorithms/baselines-and-trends.md.
public struct DailyValues: Hashable, Sendable {
    public enum Mode: Hashable, Sendable {
        /// Everything the record holds now, also readings that arrived late.
        case rebuilt
        /// Only what the record had seen by `asOf`.
        case asKnown
    }

    /// Calculating before the first import is complete would mistake what is still missing for a gap.
    public enum NotReady: Error, Hashable, Sendable { case beforeTheRecord, firstImportUnfinished }

    public let mode: Mode
    /// Nothing the record saw, and no choice made, after this moment is used.
    public let asOf: Date
    public let parameters: DailyParameters
    /// By day, then in the order of `Signal.allCases`.
    public let values: [DailyValue]

    public subscript(_ signal: Signal, _ day: LocalDay) -> DailyValue? {
        guard let first = values.first?.day, day >= first, day <= values.last!.day else { return nil }
        return values[(day.number - first.number) * Signal.allCases.count + signal.position]
    }

    /// For tests of what comes after. `values` holds every signal for every day, in order.
    init(_ mode: Mode, asOf: Date, values: [DailyValue], parameters: DailyParameters = .init()) {
        self.mode = mode
        self.asOf = asOf
        self.parameters = parameters
        self.values = values
    }

    /// What the record says now about past days.
    public static func rebuilt(_ history: RecordHistory, days: ClosedRange<LocalDay>, now: Date,
                               parameters: DailyParameters = .init()) throws(NotReady) -> DailyValues {
        try .init(.rebuilt, history, days, asOf: now, parameters)
    }

    /// What the app could have said at `time`. Later readings, corrections and choices don't change it.
    public static func asKnown(_ history: RecordHistory, days: ClosedRange<LocalDay>, at time: Date,
                               parameters: DailyParameters = .init()) throws(NotReady) -> DailyValues {
        try .init(.asKnown, history, days, asOf: time, parameters)
    }

    private init(_ mode: Mode, _ history: RecordHistory, _ days: ClosedRange<LocalDay>, asOf: Date,
                 _ parameters: DailyParameters) throws(NotReady) {
        guard asOf >= history.info.startedAt else { throw .beforeTheRecord }
        // Records from before this was noted: the last sync is late enough to be safe.
        let imported = history.settings.first { $0.name == .firstImport }?.date ?? history.info.lastSync
        guard let imported, imported <= asOf else { throw .firstImportUnfinished }
        self.mode = mode
        self.asOf = asOf
        self.parameters = parameters
        var calculation = DailyCalculation(history, asOf: asOf, parameters: parameters)
        values = calculation.run(days)
    }
}

/// Works through the days in order, because each night is judged by the nights before it.
/// For a day, it only uses records that ended on that day or before it, whatever else is there.
struct DailyCalculation {
    private struct Night {
        var onset: Date
        var wake: Date
        var asleep: IntervalSet
        var stages: IntervalSet
        var segments: Int
        var sources: Set<String>
    }
    private struct UsableHRV { var ln: Double; var heartRate: Double? }
    private struct Midpoint { var minutes: Double; var sources: Set<String>; var isCertain: Bool }
    /// Any reading of a watch from `openSince` on could have made another one the main watch. Nil: none could.
    private struct Pick { var watch: DailyValue.Watch; var openSince: LocalDay? }

    /// The watch is picked by the types a night is made of.
    private static let watchTypes: Set<MetricType> = [.heartRate, .hrvSDNN, .sleepAnalysis]

    private let p: DailyParameters
    private let asOf: Date
    private let startedAt: Date
    private let settings: [SettingChange]
    private let states: [MetricType: RecordState]
    private let zones: ZoneTimeline
    private let startingZone: StartingZone

    private let readings: [MetricType: [QuantitySample]]
    private let sleep: [SleepSegment]
    private let restingByDay: [LocalDay: [(sample: QuantitySample, seen: Date)]]
    private let workouts: WorkoutIndex
    private let mindful: IntervalSet
    private let firstDay: [MetricType: LocalDay]
    /// For each watch: when its readings ended, in order, and the last one on each day.
    private let watchTimes: [String: [Date]]
    private let watchDays: [String: [LocalDay: Date]]
    /// The first day the record or the settings mention each watch, also in readings that can't be used now.
    /// Only says how sure a result is.
    private let knownWatches: [String: LocalDay]
    private let gaps: [MetricType: Set<LocalDay>]

    // Filled in day by day.
    private var usableHRV: [LocalDay: [UsableHRV]] = [:]
    private var midpoints: [LocalDay: Midpoint] = [:]
    private var incompleteNights: Set<LocalDay> = []

    init(_ history: RecordHistory, asOf: Date, parameters: DailyParameters) {
        p = parameters
        self.asOf = asOf
        startedAt = history.info.startedAt
        let states = history.states
        self.states = states
        let settings = history.settings.filter { $0.date <= asOf }
        self.settings = settings
        let startingZone = StartingZone(startedAt: startedAt, log: settings)
        self.startingZone = startingZone

        let entries = history.entries
            .filter { $0.firstObservedAt <= asOf && history.isUsable($0.record) }
            .sorted { HealthRecord.order($0.record, $1.record) }
        let zones = ZoneTimeline(records: entries.map(\.record), startingZone: startingZone.identifier)
        self.zones = zones

        var sleep: [SleepSegment] = [], active: [WorkoutRecord] = [], mindful: [IntervalSet.Span] = []
        var resting: [LocalDay: [(QuantitySample, Date)]] = [:]
        var readings: [MetricType: [QuantitySample]] = [:], firstDay: [MetricType: LocalDay] = [:]
        var watchTimes: [String: [Date]] = [:], watchDays: [String: [LocalDay: Date]] = [:]
        for entry in entries {
            let r = entry.record
            // Apple's daily value belongs to the day it starts on. It may end at midnight.
            let day = zones.day(r.metric == .restingHeartRate ? r.start : r.end)
            firstDay[r.metric] = min(firstDay[r.metric] ?? day, day)
            if Self.watchTypes.contains(r.metric), r.source.isAppleWatchHardware {
                watchTimes[r.source.key, default: []].append(r.end)
                watchDays[r.source.key, default: [:]][day] = max(watchDays[r.source.key]?[day] ?? .distantPast, r.end)
            }
            switch r.metric {
            case .sleepAnalysis: if let s = r.sleep { sleep.append(s) }
            case .workouts: if let w = r.workout { active.append(w) }
            // An instant still counts, as in the audit.
            case .mindfulSession: mindful.append(.init(r.start, max(r.end, r.start.addingTimeInterval(1))))
            case .restingHeartRate: if let q = r.quantity { resting[day, default: []].append((q, entry.firstObservedAt)) }
            default: if let q = r.quantity { readings[r.metric, default: []].append(q) }
            }
        }
        self.readings = readings
        self.firstDay = firstDay
        self.watchTimes = watchTimes.mapValues { $0.sorted() }
        self.watchDays = watchDays
        var known: [SampleSource: Date] = [:]
        for e in history.entries where e.record.source.isAppleWatchHardware && e.firstObservedAt <= asOf {
            known[e.record.source] = min(known[e.record.source] ?? .distantFuture, e.record.start)
        }
        let noted = settings.compactMap { change -> (String, Date)? in
            if change.name == .mainWatchChoice { return WatchChoice(note: change.value).key.map { ($0, change.date) } }
            guard change.name == .mainWatch, case .watch(let key) = WatchInUse(asOf: change.date, in: settings) else { return nil }
            return (key, change.date)
        }
        knownWatches = Dictionary(known.map { ($0.key.key, $0.value) } + noted, uniquingKeysWith: min).mapValues { zones.day($0) }
        self.sleep = sleep
        workouts = WorkoutIndex(active)
        self.mindful = IntervalSet(mindful)
        restingByDay = resting.mapValues { $0.map { (sample: $0.0, seen: $0.1) } }
        var gaps: [MetricType: Set<LocalDay>] = [:]
        for mark in history.tombstones where mark.firstObservedAt <= asOf && mark.deletedAt > asOf {
            gaps[mark.metric, default: []].insert(mark.day)
        }
        self.gaps = gaps
    }

    mutating func run(_ days: ClosedRange<LocalDay>) -> [DailyValue] {
        // Nights before the first day asked for are needed too, to judge the ones after them.
        let start = min(firstDay.values.min() ?? days.lowerBound, days.lowerBound)
        var out: [DailyValue] = []
        for number in start.number...days.upperBound.number {
            let day = LocalDay(number: number)
            let values = calculate(day)
            if days.contains(day) { out += values }
        }
        return out
    }

    private mutating func calculate(_ day: LocalDay) -> [DailyValue] {
        let segments = segments(until: day)
        let nightPick = pickWatch(day, segments), nightWatch = nightPick.watch
        let priority = SourcePriority(primaryWatchKey: nightWatch.inUse)
        let result = night(day, segments, priority)

        let place: (id: String, isCertain: Bool), offset: Int
        var night: Night?
        if case .found(let found) = result {
            night = found
            place = zone(at: found.wake)
            offset = zones.zone(at: found.wake).secondsFromGMT(for: found.wake)
            let middle = found.onset.addingTimeInterval(found.wake.timeIntervalSince(found.onset) / 2)
            // One zone for the whole night, so a trip during it doesn't bend the clock.
            midpoints[day] = Midpoint(minutes: Self.minutesOfDay(middle, zones.zone(at: found.wake)),
                                      sources: found.sources, isCertain: place.isCertain)
        } else {
            // Midday is inside the day in every zone.
            let midday = zones.startOfDay(day).addingTimeInterval(12 * 3600)
            place = zone(at: midday)
            offset = zones.zone(at: midday).secondsFromGMT(for: midday)
        }

        let dayPick = pickWatch(by: day)
        if isIncomplete(.sleepDuration, day, nightPick) { incompleteNights.insert(day) }

        func make(_ signal: Signal, _ value: Double?, _ reason: MissingReason?, used: Int = 0, excluded: Int = 0,
                  sources: Set<String> = [], pick: Pick? = nil, isCertain: Bool? = nil, quarters: Int? = nil) -> DailyValue {
            DailyValue(signal: signal, day: day, value: value, missing: value == nil ? reason : nil,
                       isIncomplete: isIncomplete(signal, day, pick ?? nightPick), used: used, excluded: excluded, sources: sources.sorted(),
                       watch: (pick ?? nightPick).watch, timeZoneId: place.id, isTimeZoneCertain: isCertain ?? place.isCertain,
                       utcOffset: isCertain ?? place.isCertain ? offset : nil,
                       hasSleepStages: signal == .restingHeartRate || signal == .sleepRegularity ? nil : night.map { !$0.stages.spans.isEmpty },
                       coveredQuarters: quarters)
        }

        var noNight: MissingReason?
        if case .none(let reason) = result { noNight = isMissing(.sleepAnalysis, day) ? .metricMissing : reason }

        var out: [DailyValue] = []
        if let night {
            let hrv = overnightHRV(night, day, priority)
            out.append(make(.overnightHRV, hrv.value, isMissing(.hrvSDNN, day) ? .metricMissing : .noOvernightHRV,
                            used: hrv.used, excluded: hrv.excluded, sources: hrv.sources))
            let heart = sleepingHeartRate(night, priority)
            out.append(make(.sleepingHeartRate, heart.value,
                            night.stages.spans.isEmpty ? .noSleepStages
                                : isMissing(.heartRate, day) ? .metricMissing : .noSleepingHeartRate,
                            used: heart.used, excluded: heart.excluded, sources: heart.sources, quarters: heart.quarters))
        } else {
            out.append(make(.overnightHRV, nil, noNight))
            out.append(make(.sleepingHeartRate, nil, noNight))
        }

        let resting = restingHeartRate(day, SourcePriority(primaryWatchKey: dayPick.watch.inUse))
        out.append(make(.restingHeartRate, resting?.sample.value,
                        isMissing(.restingHeartRate, day) ? .metricMissing : .noRestingHeartRate,
                        used: resting == nil ? 0 : 1, excluded: max(0, (restingByDay[day]?.count ?? 0) - 1),
                        sources: resting.map { [$0.sample.source.key] } ?? [], pick: dayPick))
        if let night {
            out.append(make(.sleepDuration, night.asleep.duration / 60, nil, used: night.segments, sources: night.sources))
        } else {
            out.append(make(.sleepDuration, nil, noNight))
        }

        let window = (0..<p.regularityNights).compactMap { midpoints[day.advanced(by: -$0)] }
        let isRegular = window.count >= p.minRegularityNights
        out.append(make(.sleepRegularity, isRegular ? Self.circularSpread(window.map(\.minutes)) : nil,
                        isMissing(.sleepAnalysis, day) ? .metricMissing : .sparseWindow, used: window.count,
                        sources: window.reduce(into: []) { $0.formUnion($1.sources) },
                        isCertain: window.isEmpty ? nil : window.allSatisfy(\.isCertain)))
        return out
    }

    // MARK: Watch, zone and gaps

    /// The watch for a night. Which one comes first can change when the night ended, so every order of the
    /// watches is tried once and the earliest end decides. Nothing chosen or recorded after waking up counts.
    private func pickWatch(_ day: LocalDay, _ segments: [SleepSegment]) -> Pick {
        let keys = Set(segments.filter(\.source.isAppleWatchHardware).map(\.source.key)).sorted()
        let ends = (keys.isEmpty ? [nil] : keys.map(Optional.some)).compactMap { key -> Date? in
            guard case .found(let night) = night(day, segments, SourcePriority(primaryWatchKey: key)) else { return nil }
            return night.wake
        }
        guard let first = ends.min() else { return pickWatch(by: day) }
        var pick = pickWatch(at: first)
        pick.watch.isAmbiguous = Set(ends).contains { pickWatch(at: $0).watch.inUse != pick.watch.inUse }
        return pick
    }

    /// The user's choice if that watch recorded anything in the 90 days before, or else the watch with the newest reading.
    private func pickWatch(at time: Date) -> Pick {
        let from = time.addingTimeInterval(-Double(p.lookBackDays) * 86_400)
        var latest: [String: Date] = [:]
        for (key, times) in watchTimes {
            let i = times.partitionIndex { $0 > time }
            if i > 0, times[i - 1] > from { latest[key] = times[i - 1] }
        }
        return pick(latest, at: time, since: zones.day(from))
    }

    /// The same for a day without a night, by the readings of that day and the 90 before it.
    private func pickWatch(by day: LocalDay) -> Pick {
        var latest: [String: Date] = [:]
        for (key, days) in watchDays {
            for back in 0...p.lookBackDays {
                if let time = days[day.advanced(by: -back)] { latest[key] = time; break }
            }
        }
        // A choice made later that day already counts for it.
        return pick(latest, at: zones.startOfDay(day.advanced(by: 1)).justBefore,
                    since: day.advanced(by: -p.lookBackDays))
    }

    private func pick(_ latest: [String: Date], at time: Date, since start: LocalDay) -> Pick {
        let chosen = WatchChoice(asOf: time, in: settings).key
        if let chosen, latest[chosen] != nil { return Pick(watch: .init(chosen: chosen, inUse: chosen)) }
        let newest = latest.max { ($0.value, $1.key) < ($1.value, $0.key) }
        // One lost reading of the chosen watch would have been enough. Otherwise only a newer one counts.
        return Pick(watch: .init(chosen: chosen, inUse: newest?.key),
                    openSince: chosen == nil ? newest.map { zones.day($0.value) } ?? start : start)
    }

    private func zone(at time: Date) -> (id: String, isCertain: Bool) {
        (zones.zone(at: time).identifier, zones.isRecorded(at: time) || (startingZone.isCertain && time >= startedAt))
    }

    /// That day can't be read now, or nothing had been recorded by then.
    private func isMissing(_ metric: MetricType, _ day: LocalDay) -> Bool {
        !isReadable(metric, day) || firstDay[metric].map { $0 > day } ?? true
    }

    /// Whether something the value may depend on was deleted later or can't be read now. Effects of
    /// effects, such as what judged the nights that judge this one, aren't followed further.
    private func isIncomplete(_ signal: Signal, _ day: LocalDay, _ pick: Pick) -> Bool {
        // A night starts on the day before. Earlier nights decide which HRV readings are too high.
        let from = switch signal {
        case .overnightHRV: day.advanced(by: -p.lookBackDays - 1)
        case .sleepRegularity: day.advanced(by: -p.regularityNights)
        case .sleepingHeartRate, .sleepDuration: day.advanced(by: -1)
        case .restingHeartRate: day
        }
        if signal.inputs.contains(where: { hasGap($0, from, day) || !isReadable($0, from) }) { return true }
        if signal == .sleepRegularity {
            return (0..<p.regularityNights).contains { incompleteNights.contains(day.advanced(by: -$0)) }
        }
        guard let since = pick.openSince else { return false }
        // With only one watch around, losing access to a type can't have hidden another one.
        let isOnlyWatch = knownWatches.values.count { $0 <= day } == 1
        return Self.watchTypes.contains { hasGap($0, since, day) || (!isOnlyWatch && !isReadable($0, since)) }
    }

    private func hasGap(_ metric: MetricType, _ from: LocalDay, _ to: LocalDay) -> Bool {
        gaps[metric]?.contains { $0 >= from && $0 <= to } ?? false
    }

    private func isReadable(_ metric: MetricType, _ from: LocalDay) -> Bool {
        states[metric]?.allows(zones.startOfDay(from)) ?? true
    }

    // MARK: Nights

    private enum NightResult { case found(Night), none(MissingReason) }

    /// Everything that ended by that day, as far back as one sleep can reach.
    private func segments(until day: LocalDay) -> [SleepSegment] {
        let midnight = Date(timeIntervalSince1970: Double(day.number) * 86_400)
        let from = midnight.addingTimeInterval(-60 * 3600), to = midnight.addingTimeInterval(38 * 3600)
        var i = sleep.partitionIndex { $0.start >= from }, out: [SleepSegment] = []
        while i < sleep.count, sleep[i].start < to {
            if sleep[i].end > sleep[i].start, zones.day(sleep[i].end) <= day { out.append(sleep[i]) }
            i += 1
        }
        return out
    }

    private func night(_ day: LocalDay, _ segments: [SleepSegment], _ priority: SourcePriority) -> NightResult {
        let kept = Deduplicator.sleep(segments, priority: priority, overlap: p.audit.intervalDedupOverlap)
        let bySource = Dictionary(grouping: kept, by: \.source.key).values
            .sorted { priority.precedes($0[0].source, $1[0].source) }
        var asleep = IntervalSet(), stages = IntervalSet(), awake = IntervalSet()
        for group in bySource {
            func spans(_ isIncluded: (SleepStage) -> Bool) -> IntervalSet {
                IntervalSet(group.filter { isIncluded($0.stage) }.map { .init($0.start, $0.end) })
            }
            // Being awake counts against the same source and lesser ones, never against a better one.
            awake = awake.union(spans { $0 == .awake })
            asleep = asleep.union(spans(\.isAsleep).subtracting(awake))
            stages = stages.union(spans(\.isConfirmedStage).subtracting(awake))
        }

        let gap = p.audit.sleepMergeGapMinutes * 60
        var sleeps: [[IntervalSet.Span]] = []
        for span in asleep.spans {
            if let end = sleeps.last?.last?.end, span.start.timeIntervalSince(end) <= gap {
                sleeps[sleeps.count - 1].append(span)
            } else {
                sleeps.append([span])
            }
        }
        var best: (spans: IntervalSet, wake: Date)?, reason = MissingReason.noSleep
        for spans in sleeps {
            let wake = spans.last!.end, hour = zones.clockHour(wake), set = IntervalSet(spans)
            // From 22:30 on, a sleep may go on after midnight. It belongs to the next day then.
            guard zones.day(wake) == day, hour < 24 - gap / 3600 else { continue }
            if set.duration < p.audit.minMainSleepHours * 3600 {
                if reason == .noSleep { reason = .sleepTooShort }
            } else if hour < 3 || hour > 15 {
                reason = .sleepOutsideWindow
            } else if best.map({ (set.duration, wake) > ($0.spans.duration, $0.wake) }) ?? true {
                best = (set, wake)
            }
        }
        guard let best else { return .none(reason) }
        let onset = best.spans.spans[0].start
        let used = kept.filter { $0.stage.isAsleep && best.spans.overlap($0.start, $0.end) > 0 }
        return .found(Night(onset: onset, wake: best.wake, asleep: best.spans, stages: stages.intersection(best.spans),
                            segments: used.count, sources: Set(used.map(\.source.key))))
    }

    // MARK: Values

    private typealias Result = (value: Double?, used: Int, excluded: Int, sources: Set<String>)

    private func deduplicated(_ metric: MetricType, from: Date, to: Date, _ priority: SourcePriority) -> [QuantitySample] {
        let all = readings[metric] ?? [], margin = p.audit.instantDedupSeconds
        var i = all.partitionIndex { $0.start >= from.addingTimeInterval(-margin) }, near: [QuantitySample] = []
        while i < all.count, all[i].start <= to {
            // One that ends later wasn't there yet.
            if all[i].end <= to { near.append(all[i]) }
            i += 1
        }
        return Deduplicator.instants(near, priority: priority, toleranceSeconds: margin).filter { $0.start >= from }
    }

    private mutating func overnightHRV(_ night: Night, _ day: LocalDay, _ priority: SourcePriority) -> Result {
        let samples = deduplicated(.hrvSDNN, from: night.onset, to: night.wake, priority)
        let before = p.audit.sedentaryWindowMinutes * 60
        let past = (1...p.lookBackDays).compactMap { usableHRV[day.advanced(by: -$0)] }
        var scale: RobustScale?, usualHeartRate: Double?
        if past.count >= p.minReferenceNights, past.reduce(0, { $0 + $1.count }) >= p.minReferenceReadings {
            // Sorted, so that adding them up in another order can't change a digit.
            scale = RobustScale(past.joined().map(\.ln).sorted(), fallback: p.audit.dispersionFallback)
            usualHeartRate = Stats.median(past.joined().compactMap(\.heartRate))
        }

        var usable: [UsableHRV] = [], values: [Double] = [], sources = Set<String>()
        for s in samples {
            guard s.value >= p.audit.minSDNN, s.value <= p.audit.maxSDNN else { continue }
            if let m = workouts.minutesSince(s.start), m < p.audit.workoutExclusionMinutes { continue }
            guard mindful.overlap(s.start, max(s.end, s.start.addingTimeInterval(1))) == 0 else { continue }
            // As it was at that moment: later readings neither push out an earlier one nor decide which watch comes first.
            let then = SourcePriority(primaryWatchKey: pickWatch(at: s.start).watch.inUse)
            let heart = deduplicated(.heartRate, from: s.start.addingTimeInterval(-before), to: s.start, then)
            let reading = UsableHRV(ln: log(s.value), heartRate: Stats.median(heart.map(\.value)))
            if let scale, scale.z(reading.ln) > p.audit.upperSpikeZ {
                // A real spike comes with a low heart rate. Without one it stays suspect.
                guard let hr = reading.heartRate, let usualHeartRate, hr <= usualHeartRate else { continue }
            }
            usable.append(reading)
            values.append(s.value)
            sources.insert(s.source.key)
        }
        if !usable.isEmpty { usableHRV[day] = usable }
        return (Stats.median(values), values.count, samples.count - values.count, sources)
    }

    private func sleepingHeartRate(_ night: Night, _ priority: SourcePriority)
        -> (value: Double?, used: Int, excluded: Int, sources: Set<String>, quarters: Int?) {
        let all = deduplicated(.heartRate, from: night.onset, to: night.wake, priority)
        // Both ends count, as in the audit.
        let used = all.filter { r in night.stages.contains(r.start) || night.stages.spans.contains { $0.end == r.start } }
        return (Stats.median(used.map(\.value)), used.count, all.count - used.count, Set(used.map(\.source.key)),
                night.stages.spans.isEmpty ? nil : Self.quarters(of: night.stages, with: used.map(\.start)))
    }

    /// The best source, then its newest version. Apple may replace the value of a day later. The version that
    /// covers more of the day is the newer one, whatever arrived first. When it arrived only breaks ties.
    private func restingHeartRate(_ day: LocalDay, _ priority: SourcePriority) -> (sample: QuantitySample, seen: Date)? {
        restingByDay[day]?.max { a, b in
            if a.sample.source.key != b.sample.source.key { return priority.precedes(b.sample.source, a.sample.source) }
            return (a.sample.end, a.seen, a.sample.id.uuidString) < (b.sample.end, b.seen, b.sample.id.uuidString)
        }
    }

    /// How many equal quarters of this time hold at least one of the moments. Gaps don't count as time.
    static func quarters(of set: IntervalSet, with times: [Date]) -> Int {
        Set(times.map { time in
            let before = set.spans.reduce(0) { $0 + max(0, min(time, $1.end).timeIntervalSince($1.start)) }
            return min(3, Int(4 * before / set.duration))
        }).count
    }

    // MARK: The clock as a circle

    static func minutesOfDay(_ time: Date, _ zone: TimeZone) -> Double {
        let local = (time.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: time))) / 60
        return local - (local / 1440).rounded(.down) * 1440
    }

    /// Median distance to the time of day that has the smallest total distance to all of them.
    static func circularSpread(_ times: [Double]) -> Double? {
        func distance(_ a: Double, _ b: Double) -> Double { let d = abs(a - b); return min(d, 1440 - d) }
        // Sorted first, so equal totals always give the same centre.
        let times = times.sorted()
        let totals = times.map { t in times.reduce(0) { $0 + distance(t, $1) } }
        guard let i = totals.indices.min(by: { totals[$0] < totals[$1] }) else { return nil }
        return Stats.median(times.map { distance(times[i], $0) })
    }
}
