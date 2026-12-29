import Foundation
import HealthKit
import PulseMoodCore

/// Small steps for the on-device record: what was added or deleted since the last one.
extension HealthKitReader: ChangeSource {
    public func changes(_ metric: MetricType, after anchor: Data?, from start: Date, limit: Int) async throws -> ChangeBatch {
        var position: HKQueryAnchor?
        if let anchor {
            position = try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: anchor)
            if position == nil { throw RecordError.unusableAnchor }
        }
        // The period must stay the same from call to call, because the anchor belongs to this query.
        let result = try await HKAnchoredObjectQueryDescriptor(
            predicates: [Self.samples(metric, from: start, to: nil)], anchor: position, limit: limit
        ).result(for: store)
        return ChangeBatch(
            inserted: result.addedSamples.compactMap { Self.record($0, metric) },
            deleted: Set(result.deletedObjects.map(\.uuid)),
            anchor: try NSKeyedArchiver.archivedData(withRootObject: result.newAnchor, requiringSecureCoding: true),
            isEmpty: result.addedSamples.isEmpty && result.deletedObjects.isEmpty)
    }

    public func identifiers(_ metric: MetricType, from start: Date, to end: Date) async throws -> Set<UUID> {
        Set(try await HKSampleQueryDescriptor(predicates: [Self.samples(metric, from: start, to: end)], sortDescriptors: [])
            .result(for: store).map(\.uuid))
    }

    public func hasAny(_ metric: MetricType, from start: Date) async throws -> Bool {
        try await !HKSampleQueryDescriptor(predicates: [Self.samples(metric, from: start, to: nil)], sortDescriptors: [], limit: 1)
            .result(for: store).isEmpty
    }

    private static func samples(_ metric: MetricType, from start: Date, to end: Date?) -> HKSamplePredicate<HKSample> {
        .sample(type: objectType(metric), predicate: HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate))
    }

    /// Nil for a sleep stage this version doesn't know.
    private static func record(_ s: HKSample, _ metric: MetricType) -> HealthRecord? {
        switch s {
        case let s as HKQuantitySample: quantity(s, metric).map(HealthRecord.init)
        case let s as HKWorkout: HealthRecord(workout(s))
        case let s as HKCategorySample where metric == .sleepAnalysis: sleep(s).map(HealthRecord.init)
        case let s as HKCategorySample: HealthRecord(mindful(s))
        default: nil
        }
    }
}
