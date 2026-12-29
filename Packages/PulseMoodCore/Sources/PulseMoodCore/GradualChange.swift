import Foundation

/// Provisional. The limit was picked in simulations: docs/algorithms/gradual-change.md.
public struct ChangeParameters: Hashable, Sendable {
    public enum GapPolicy: String, CaseIterable, Sendable {
        /// Any missing night starts the count again.
        case strict
        /// Up to three in a row don't, the fourth does.
        case pause
        /// None do. Only the 21 days limit the count.
        case permissive
    }

    public var version = "0.2.0-provisional"
    /// How far the medians must be apart, in spreads of the earlier days.
    public var limit = 0.9
    public var recentDays = 30
    public var earlierDays = 60
    public var minRecent = 20
    public var minEarlier = 30
    /// This many nights within this many days.
    public var nights = 14
    public var withinDays = 21
    public var gapPolicy = GapPolicy.pause

    public init() {}
}

/// Finds changes that hold for weeks in a row of daily numbers, one day at a time. It never looks ahead.
public struct ChangeDetector: Hashable, Sendable {
    public struct Note: Hashable, Sendable {
        /// Place in the row of the day the note was made, and of the first night that counted.
        public var day: Int
        public var since: Int
        public var isRise: Bool
        public var shift: Shift
    }

    /// The last 30 days, this one included, against the 60 before them.
    public struct Shift: Hashable, Sendable {
        public var recent: Double
        public var earlier: Double
        /// The difference in spreads of the earlier days.
        public var size: Double
    }

    private let p: ChangeParameters
    private var isRise: Bool?
    private var counted: [Int] = []
    private var missing = 0
    private var isNoted = false

    public init(_ parameters: ChangeParameters = .init()) { p = parameters }

    /// Nil if this day has no value, either side has too few, or the earlier days hardly differ.
    /// Days before the row count as missing, so it doesn't matter how many of them the row starts with.
    public static func shift(_ x: [Double?], at day: Int, _ p: ChangeParameters = .init(),
                             spread: ([Double]) -> RobustScale?) -> Shift? {
        let middle = day + 1 - p.recentDays
        guard x[day] != nil, middle > 0 else { return nil }
        let recent = x[middle...day].compactMap { $0 }, earlier = x[max(0, middle - p.earlierDays)..<middle].compactMap { $0 }
        guard recent.count >= p.minRecent, earlier.count >= p.minEarlier, let scale = spread(earlier),
              let median = Stats.median(recent) else { return nil }
        return Shift(recent: median, earlier: scale.median, size: scale.z(median))
    }

    /// Call once for every day in order, with nil for one that can't be judged.
    public mutating func add(_ shift: Shift?, on day: Int) -> Note? {
        guard let shift else {
            missing += 1
            // This only starts the count again. A change that was noted stays noted, or it would be told twice.
            if p.gapPolicy == .strict || (p.gapPolicy == .pause && missing > 3) { counted = [] }
            return nil
        }
        missing = 0
        guard abs(shift.size) >= p.limit else {
            (isRise, counted, isNoted) = (nil, [], false)
            return nil
        }
        if isRise != (shift.size > 0) { (isRise, counted, isNoted) = (shift.size > 0, [], false) }
        counted = counted.filter { day - $0 < p.withinDays } + [day]
        guard !isNoted, counted.count >= p.nights else { return nil }
        isNoted = true
        return Note(day: day, since: counted[0], isRise: shift.size > 0, shift: shift)
    }
}

/// A note that one signal was higher or lower in the last 30 days than in the 60 before. It doesn't say why, whether
/// that is good, or that it will last.
public struct GradualChange: Hashable, Sendable {
    public var signal: Signal
    /// The day it was noted. It doesn't change afterwards.
    public var day: LocalDay
    /// The first of the nights that led to it.
    public var since: LocalDay
    public var isRise: Bool
    /// Medians in the unit of the signal, for the 30 days up to the note and the 60 before them.
    public var recent: Double
    public var earlier: Double
    /// The difference in spreads of the earlier days. For HRV, on the scale of its natural logarithm.
    public var size: Double
    /// More than one watch made the values, or it isn't sure that the main one did. That may explain the change.
    public var mayBeWatch: Bool
}

/// Notes on gradual change, from daily values. Calculated every time and never stored.
public struct GradualChanges: Hashable, Sendable {
    public let parameters: ChangeParameters
    /// By day, then in the order of `Signal.allCases`.
    public let notes: [GradualChange]
    /// Regularity gets no notes: neighbouring values share 13 of their 14 nights.
    public static let signals = Signal.allCases.filter { $0 != .sleepRegularity }

    public init(_ baselines: Baselines, parameters: ChangeParameters = .init()) {
        self.parameters = parameters
        notes = Self.signals.flatMap { Self.notes($0, baselines, parameters) }
            .filter { baselines.days.contains($0.day) }
            .sorted { ($0.day, $0.signal.position) < ($1.day, $1.signal.position) }
    }

    private static func notes(_ signal: Signal, _ baselines: Baselines, _ p: ChangeParameters) -> [GradualChange] {
        let all = baselines.series(signal), isLog = signal == .overnightHRV
        let x = all.map { v in v.flatMap(\.value).map { isLog ? log($0) : $0 } }
        // From the first record on, whatever days were asked for. Otherwise an old change could look new.
        var detector = ChangeDetector(p)
        return all.indices.compactMap { i in
            let shift = ChangeDetector.shift(x, at: i, p) { baselines.parameters.spread($0, signal) }
            guard let note = detector.add(shift, on: i) else { return nil }
            let used = all[max(0, i + 1 - p.recentDays - p.earlierDays)...i].compactMap { $0 }
            let watches = Set(used.flatMap(\.sources).filter(SampleSource.isAppleWatch(key:)))
            let first = baselines.daily.values[0].day
            return GradualChange(signal: signal, day: first.advanced(by: note.day), since: first.advanced(by: note.since),
                                 isRise: note.isRise, recent: isLog ? exp(note.shift.recent) : note.shift.recent,
                                 earlier: isLog ? exp(note.shift.earlier) : note.shift.earlier, size: note.shift.size,
                                 mayBeWatch: watches.count > 1 || used.contains { $0.maker == nil })
        }
    }
}
