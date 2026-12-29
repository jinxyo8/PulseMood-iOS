#if DEBUG && targetEnvironment(simulator)
import Foundation
import PulseMoodCore

/// Stands in for HealthKit in the button tests, because a simulated iPhone has no Health history and
/// can't change access halfway. `-fakeReads full,none,partial` answers the first read with
/// made-up history, the second with nothing, and so on. `twoWatches` adds an older watch. Not compiled into builds for a real iPhone.
struct FakeReads {
    private struct Interrupted: LocalizedError { var errorDescription: String? { "The read was interrupted." } }
    private var steps: [Substring]

    init?() {
        guard let list = UserDefaults.standard.string(forKey: "fakeReads") else { return nil }
        steps = list.split(separator: ",")
    }

    /// Nil once the list is used up.
    mutating func next(days: Int) throws -> HealthSnapshot? {
        guard !steps.isEmpty else { return nil }
        let full = SyntheticData.snapshot(days: days, endingAt: Calendar.current.startOfDay(for: .now),
                                          timeZoneId: TimeZone.current.identifier)
        switch steps.removeFirst() {
        case "none": return full.removing(Set(MetricType.allCases))
        case "partial": return full.removing([.heartRate, .workouts])
        case "twoWatches": return withOlderWatch(full)
        case "error": throw Interrupted()
        default: return full
        }
    }

    /// An older watch also recorded heart rate in the first weeks.
    private func withOlderWatch(_ history: HealthSnapshot) -> HealthSnapshot {
        let older = SampleSource(bundleId: "com.apple.health.older", deviceModel: "Watch6,1", osVersion: "10.0")
        let until = history.windowStart.addingTimeInterval(30 * 86_400)
        var out = history
        out.quantities += history.quantities.filter { $0.metric == .heartRate && $0.start < until }
            .map { QuantitySample(metric: .heartRate, value: $0.value, start: $0.start, end: $0.end, source: older) }
        return out
    }
}

/// The same made-up history in small steps, for the on-device record. `-fakeDeletes workouts` reports
/// every workout as deleted, as if that happened in Health since the last launch.
struct FakeChanges: ChangeSource {
    private let records: [MetricType: [HealthRecord]]
    private let deleted: Set<MetricType>

    init?() {
        guard UserDefaults.standard.string(forKey: "fakeReads") != nil else { return nil }
        let history = SyntheticData.snapshot(days: 90, endingAt: Calendar.current.startOfDay(for: .now),
                                             timeZoneId: TimeZone.current.identifier)
        records = Dictionary(grouping: history.records, by: \.metric)
        let names = UserDefaults.standard.string(forKey: "fakeDeletes")?.split(separator: ",") ?? []
        deleted = Set(names.compactMap { MetricType(rawValue: String($0)) })
    }

    func changes(_ metric: MetricType, after anchor: Data?, from start: Date, limit: Int) async throws -> ChangeBatch {
        let all = records[metric] ?? []
        let done = anchor.flatMap { Int(String(decoding: $0, as: UTF8.self)) } ?? 0
        if deleted.contains(metric) {
            return ChangeBatch(inserted: [], deleted: done == -1 ? [] : Set(all.map(\.id)), anchor: Data("-1".utf8))
        }
        let next = all.dropFirst(max(done, 0)).prefix(limit)
        return ChangeBatch(inserted: Array(next), deleted: [], anchor: Data(String(max(done, 0) + next.count).utf8))
    }

    func identifiers(_ metric: MetricType, from start: Date, to end: Date) async throws -> Set<UUID> {
        deleted.contains(metric) ? [] : Set((records[metric] ?? []).filter { $0.start >= start && $0.start < end }.map(\.id))
    }

    func hasAny(_ metric: MetricType, from start: Date) async throws -> Bool {
        !deleted.contains(metric) && records[metric]?.isEmpty == false
    }

    func readableFrom() async throws -> [MetricType: Date]? { [:] }
}
#endif
