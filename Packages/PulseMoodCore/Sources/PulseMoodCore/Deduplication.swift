import Foundation

/// Source ranking: the user's main Apple Watch, then any
/// other Apple Watch, then phones, accessories and third-party apps.
public struct SourcePriority: Sendable {
    public let primaryWatchKey: String?

    /// A designated watch without any data here can't be the main one, so the automatic choice steps in.
    public init(snapshot: HealthSnapshot, designated: String?) {
        if let designated, snapshot.quantities.contains(where: { $0.source.key == designated })
            || snapshot.sleep.contains(where: { $0.source.key == designated }) {
            primaryWatchKey = designated
            return
        }
        // The watch that recorded most recently.
        var latest: [String: Date] = [:]
        for q in snapshot.quantities where q.source.isAppleWatchHardware {
            latest[q.source.key] = max(latest[q.source.key] ?? .distantPast, q.end)
        }
        primaryWatchKey = latest.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
    }

    init(primaryWatchKey: String?) { self.primaryWatchKey = primaryWatchKey }

    public func rank(_ source: SampleSource) -> Int {
        if source.key == primaryWatchKey { return 0 }
        return source.isAppleWatchHardware ? 1 : 2
    }

    /// Total order over sources, so ties never depend on input order.
    func precedes(_ a: SampleSource, _ b: SampleSource) -> Bool {
        let ra = rank(a), rb = rank(b)
        if ra != rb { return ra < rb }
        let pa = a.bundleId.hasPrefix("com.apple."), pb = b.bundleId.hasPrefix("com.apple.")
        if pa != pb { return pa }
        return a.key < b.key
    }
}

public enum Deduplicator {
    /// Point-in-time metrics: a lower-priority sample within ±15 s of a kept
    /// sample from a better source is dropped. Samples from one source never
    /// suppress each other, except exact repeats.
    public static func instants(_ samples: [QuantitySample], priority: SourcePriority,
                                toleranceSeconds: Double) -> [QuantitySample] {
        var kept: [QuantitySample] = []
        for group in groups(samples, source: \.source, priority: priority) {
            let candidates = unique(group)
            let accepted = kept.map(\.start)
            kept += candidates.filter { c in
                let i = accepted.partitionIndex { $0 >= c.start.addingTimeInterval(-toleranceSeconds) }
                return i == accepted.count || accepted[i] > c.start.addingTimeInterval(toleranceSeconds)
            }
            kept.sort(by: order)
        }
        return kept
    }

    /// Metrics that cover a period: a lower-priority record is dropped when more
    /// than half of it is already covered by better sources.
    public static func intervals(_ samples: [QuantitySample], priority: SourcePriority,
                                 overlap: Double) -> [QuantitySample] {
        var kept: [QuantitySample] = []
        var covered = IntervalSet()
        for group in groups(samples, source: \.source, priority: priority) {
            let accepted = unique(group).filter { !isCovered($0.start, $0.end, by: covered, limit: overlap) }
            covered = covered.union(IntervalSet(accepted.map { .init($0.start, $0.end) }))
            kept += accepted
        }
        return kept.sorted(by: order)
    }

    public static func sleep(_ segments: [SleepSegment], priority: SourcePriority,
                             overlap: Double) -> [SleepSegment] {
        var kept: [SleepSegment] = []
        var covered = IntervalSet()
        // "In bed" is not sleep and must not hide another source's stages.
        for group in groups(segments.filter { $0.stage != .inBed }, source: \.source, priority: priority) {
            var seen = Set<String>()
            let accepted = group.filter {
                seen.insert("\($0.stage.rawValue)|\($0.start.timeIntervalSince1970)|\($0.end.timeIntervalSince1970)").inserted
                    && !isCovered($0.start, $0.end, by: covered, limit: overlap)
            }
            covered = covered.union(IntervalSet(accepted.map { .init($0.start, $0.end) }))
            kept += accepted
        }
        return kept.sorted { ($0.start, $0.end, $0.id.uuidString) < ($1.start, $1.end, $1.id.uuidString) }
    }

    /// At most one resting heart rate per local day: best source, then the latest revision.
    public static func restingHeartRate(_ samples: [QuantitySample], priority: SourcePriority,
                                        zones: ZoneTimeline) -> [QuantitySample] {
        var best: [LocalDay: QuantitySample] = [:]
        for s in samples {
            let day = zones.day(s.start)
            guard let current = best[day] else { best[day] = s; continue }
            let wins: Bool
            if s.source.key != current.source.key {
                wins = priority.precedes(s.source, current.source)
            } else {
                wins = (s.end, s.id.uuidString) > (current.end, current.id.uuidString)
            }
            if wins { best[day] = s }
        }
        return best.values.sorted(by: order)
    }

    static func order(_ a: QuantitySample, _ b: QuantitySample) -> Bool {
        if a.start != b.start { return a.start < b.start }
        if a.end != b.end { return a.end < b.end }
        return a.id.uuidString < b.id.uuidString
    }

    private static func isCovered(_ start: Date, _ end: Date, by set: IntervalSet, limit: Double) -> Bool {
        let length = end.timeIntervalSince(start)
        return length > 0 ? set.overlap(start, end) / length > limit : set.contains(start)
    }

    private static func groups<T>(_ items: [T], source: (T) -> SampleSource, priority: SourcePriority) -> [[T]] {
        let byKey = Dictionary(grouping: items) { source($0).key }
        return byKey.values.sorted { priority.precedes(source($0[0]), source($1[0])) }
    }

    private static func unique(_ samples: [QuantitySample]) -> [QuantitySample] {
        struct Key: Hashable { var start: Date, end: Date, value: Double }
        var seen = Set<Key>()
        return samples.sorted(by: order).filter { seen.insert(Key(start: $0.start, end: $0.end, value: $0.value)).inserted }
    }
}
