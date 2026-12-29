import Foundation

/// A calendar date with no time zone, stored as days since 1970-01-01.
public struct LocalDay: Codable, Hashable, Comparable, Sendable, CustomStringConvertible {
    public var number: Int
    public init(number: Int) { self.number = number }

    public init(_ date: Date, in zone: TimeZone) {
        let local = date.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: date))
        number = Int((local / 86400).rounded(.down))
    }

    public static func < (a: Self, b: Self) -> Bool { a.number < b.number }
    public func advanced(by n: Int) -> LocalDay { LocalDay(number: number + n) }

    /// yyyy-MM-dd (civil-from-days, proleptic Gregorian).
    public var description: String {
        let z = number + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        let y = yoe + era * 400 + (m <= 2 ? 1 : 0)
        func pad(_ n: Int, _ w: Int) -> String {
            let s = String(n)
            return String(repeating: "0", count: max(0, w - s.count)) + s
        }
        return "\(pad(y, 4))-\(pad(m, 2))-\(pad(d, 2))"
    }
}

/// Which time zone the user was in at a given moment. Most HealthKit samples
/// carry no zone, so the zone of the latest preceding zoned record is used.
public struct ZoneTimeline: Sendable {
    private let starts: [Date]
    private let zones: [TimeZone]
    private let fallback: TimeZone

    /// False: a moment before the first record takes the fallback, never the zone of a later record.
    private let looksAhead: Bool

    public init(snapshot: HealthSnapshot) {
        // Only system-written records: some third-party apps stamp everything as UTC.
        let sleep = snapshot.sleep.filter { $0.source.bundleId.hasPrefix("com.apple.") }.map { ($0.start, $0.timeZoneId) }
        let quantities = snapshot.quantities.filter { $0.source.bundleId.hasPrefix("com.apple.") }.map { ($0.start, $0.timeZoneId) }
        self.init(points: sleep + quantities, fallback: snapshot.defaultTimeZoneId, looksAhead: true)
    }

    /// Only looks back: a moment takes the zone of the last record that had ended by then, or else `startingZone`.
    init(records: [HealthRecord], startingZone: String) {
        self.init(points: records.filter { $0.source.bundleId.hasPrefix("com.apple.") }.map { ($0.end, $0.timeZoneId) },
                  fallback: startingZone, looksAhead: false)
    }

    private init(points: [(Date, String?)], fallback: String, looksAhead: Bool) {
        self.fallback = TimeZone(identifier: fallback) ?? TimeZone(identifier: "UTC")!
        self.looksAhead = looksAhead
        let points = points.compactMap { date, id in id.map { (date, $0) } }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }
        var starts: [Date] = [], zones: [TimeZone] = []
        for (date, id) in points where zones.last?.identifier != id {
            guard let zone = TimeZone(identifier: id) else { continue }
            // Zones equal by identifier only need one entry.
            if zones.last?.identifier == zone.identifier { continue }
            starts.append(date)
            zones.append(zone)
        }
        self.starts = starts
        self.zones = zones
    }

    /// Whether a record says which zone it was, by then.
    func isRecorded(at date: Date) -> Bool { starts.first.map { $0 <= date } ?? false }

    public func zone(at date: Date) -> TimeZone {
        let i = starts.partitionIndex { $0 > date }
        if i > 0 { return zones[i - 1] }
        return (looksAhead ? zones.first : nil) ?? fallback
    }

    public func day(_ date: Date) -> LocalDay { LocalDay(date, in: zone(at: date)) }

    /// Hours since local midnight, 0..<24.
    public func clockHour(_ date: Date) -> Double {
        let local = date.timeIntervalSince1970 + Double(zone(at: date).secondsFromGMT(for: date))
        return (local - (local / 86400).rounded(.down) * 86400) / 3600
    }

    /// First instant of a local day.
    public func startOfDay(_ day: LocalDay) -> Date {
        let utcMidnight = Date(timeIntervalSince1970: Double(day.number) * 86400)
        let zone = zone(at: utcMidnight)
        let first = utcMidnight.addingTimeInterval(-Double(zone.secondsFromGMT(for: utcMidnight)))
        // A second pass corrects days next to a daylight-saving change.
        return utcMidnight.addingTimeInterval(-Double(zone.secondsFromGMT(for: first)))
    }
}

extension Date {
    /// The latest moment that is earlier than this one.
    var justBefore: Date { Date(timeIntervalSinceReferenceDate: timeIntervalSinceReferenceDate.nextDown) }
}

extension Array {
    /// First index whose element satisfies `predicate`, in an array already partitioned by it.
    func partitionIndex(where predicate: (Element) -> Bool) -> Int {
        var lo = 0, hi = count
        while lo < hi {
            let mid = (lo + hi) / 2
            if predicate(self[mid]) { hi = mid } else { lo = mid + 1 }
        }
        return lo
    }
}

/// A sorted set of non-overlapping half-open intervals. Overlaps merge on
/// creation, so time is never counted twice (TC-10).
public struct IntervalSet: Hashable, Sendable {
    public struct Span: Hashable, Sendable {
        public var start: Date
        public var end: Date
        public init(_ start: Date, _ end: Date) { self.start = start; self.end = end }
        public var duration: TimeInterval { end.timeIntervalSince(start) }
    }

    public private(set) var spans: [Span]

    public init(_ input: [Span] = []) {
        var out: [Span] = []
        for s in input.filter({ $0.end > $0.start }).sorted(by: { ($0.start, $0.end) < ($1.start, $1.end) }) {
            if let last = out.last, s.start <= last.end {
                out[out.count - 1].end = max(last.end, s.end)
            } else {
                out.append(s)
            }
        }
        spans = out
    }

    public var duration: TimeInterval { spans.reduce(0) { $0 + $1.duration } }

    public func union(_ other: IntervalSet) -> IntervalSet { IntervalSet(spans + other.spans) }

    public func intersection(_ other: IntervalSet) -> IntervalSet {
        var out: [Span] = [], i = 0, j = 0
        while i < spans.count, j < other.spans.count {
            let a = spans[i], b = other.spans[j]
            let lo = max(a.start, b.start), hi = min(a.end, b.end)
            if hi > lo { out.append(Span(lo, hi)) }
            if a.end < b.end { i += 1 } else { j += 1 }
        }
        return IntervalSet(out)
    }

    public func subtracting(_ other: IntervalSet) -> IntervalSet {
        var out: [Span] = [], j = 0
        for s in spans {
            var cursor = s.start
            while j < other.spans.count, other.spans[j].end <= s.start { j += 1 }
            var k = j
            while k < other.spans.count, other.spans[k].start < s.end {
                if other.spans[k].start > cursor { out.append(Span(cursor, other.spans[k].start)) }
                cursor = max(cursor, other.spans[k].end)
                k += 1
            }
            if cursor < s.end { out.append(Span(cursor, s.end)) }
        }
        return IntervalSet(out)
    }

    public func contains(_ t: Date) -> Bool {
        let i = spans.partitionIndex { $0.start > t }
        return i > 0 && t < spans[i - 1].end
    }

    /// Seconds of [start, end) covered by this set.
    public func overlap(_ start: Date, _ end: Date) -> TimeInterval {
        var i = spans.partitionIndex { $0.end > start }, total = 0.0
        while i < spans.count, spans[i].start < end {
            total += min(spans[i].end, end).timeIntervalSince(max(spans[i].start, start))
            i += 1
        }
        return total
    }
}
