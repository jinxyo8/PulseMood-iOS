import Foundation
import HealthKit
import PulseMoodCore

/// Reads HealthKit into a frozen `HealthSnapshot`. Read-only: it never asks to write.
public struct HealthKitReader: Sendable {
    public enum ReaderError: LocalizedError {
        case unavailable
        public var errorDescription: String? { String(localized: "Health data isn't available on this device.") }
    }

    private let store = HKHealthStore()

    public init() {}

    private static let quantityTypes: [(metric: MetricType, id: HKQuantityTypeIdentifier, unit: HKUnit)] = {
        let perMinute = HKUnit.count().unitDivided(by: .minute())
        return [
            (.hrvSDNN, .heartRateVariabilitySDNN, .secondUnit(with: .milli)),
            (.heartRate, .heartRate, perMinute),
            (.restingHeartRate, .restingHeartRate, perMinute),
            (.wristTemperature, .appleSleepingWristTemperature, .degreeCelsius()),
            (.respiratoryRate, .respiratoryRate, perMinute),
            (.stepCount, .stepCount, .count()),
            (.dietaryCaffeine, .dietaryCaffeine, .gramUnit(with: .milli)),
            (.dietaryWater, .dietaryWater, .literUnit(with: .milli)),
        ]
    }()

    private static func objectType(_ metric: MetricType) -> HKObjectType {
        switch metric {
        case .sleepAnalysis: return HKCategoryType(.sleepAnalysis)
        case .mindfulSession: return HKCategoryType(.mindfulSession)
        case .workouts: return HKObjectType.workoutType()
        default: return HKQuantityType(quantityTypes.first { $0.metric == metric }!.id)
        }
    }

    public func requestAuthorization() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw ReaderError.unavailable }
        try await store.requestAuthorization(toShare: [], read: Set(MetricType.allCases.map(Self.objectType)))
    }

    /// Reads whole local days ending at the most recent midnight.
    public func snapshot(days: Int, now: Date = .now, calendar: Calendar = .current,
                         progress: @Sendable (MetricType) async -> Void = { _ in }) async throws -> HealthSnapshot {
        let end = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -days, to: end)!
        var out = HealthSnapshot(windowStart: start, windowEnd: end, defaultTimeZoneId: calendar.timeZone.identifier)
        out.readableFrom = try await readableFrom()

        for type in Self.quantityTypes {
            await progress(type.metric)
            for (from, to) in Self.months(start, end) {
                let samples = try await HKSampleQueryDescriptor(
                    predicates: [.quantitySample(type: HKQuantityType(type.id), predicate: Self.range(from, to))],
                    sortDescriptors: [SortDescriptor(\.startDate)]
                ).result(for: store)
                out.quantities += samples.map { s in
                    QuantitySample(id: s.uuid, metric: type.metric, value: s.quantity.doubleValue(for: type.unit),
                                   start: s.startDate, end: s.endDate, source: Self.source(s), timeZoneId: Self.zone(s))
                }
            }
        }

        await progress(.sleepAnalysis)
        // Half a day early, so the first night isn't cut off at midnight.
        for (from, to) in Self.months(start.addingTimeInterval(-43_200), end) {
            out.sleep += try await categories(.sleepAnalysis, from, to).compactMap { s in
                Self.stage(s.value).map {
                    SleepSegment(id: s.uuid, stage: $0, start: s.startDate, end: s.endDate,
                                 source: Self.source(s), timeZoneId: Self.zone(s))
                }
            }
        }

        await progress(.mindfulSession)
        out.mindful = try await categories(.mindfulSession, start, end).map {
            MindfulRecord(id: $0.uuid, start: $0.startDate, end: $0.endDate, source: Self.source($0))
        }

        await progress(.workouts)
        out.workouts = try await HKSampleQueryDescriptor(
            predicates: [.workout(Self.range(start, end))], sortDescriptors: [SortDescriptor(\.startDate)]
        ).result(for: store).map {
            WorkoutRecord(id: $0.uuid, activity: String($0.workoutActivityType.rawValue),
                          start: $0.startDate, end: $0.endDate, source: Self.source($0))
        }
        return out
    }

    /// iOS 27 lets people share only recent history. Types with full or no access are absent from
    /// the answer, and HealthKit does not say which of the two it is.
    /// Xcode 26 doesn't know this call. A build made with it only runs tests and leaves the answer out.
    private func readableFrom() async throws -> [MetricType: Date] {
        #if compiler(>=6.4)
        guard #available(iOS 27.0, watchOS 27.0, *) else { return [:] }
        let dates = try await store.earliestAuthorizedSampleDate(for: Set(MetricType.allCases.map(Self.objectType)))
        var out: [MetricType: Date] = [:]
        for metric in MetricType.allCases { out[metric] = dates[Self.objectType(metric)] }
        return out
        #else
        return [:]
        #endif
    }

    private func categories(_ id: HKCategoryTypeIdentifier, _ from: Date, _ to: Date) async throws -> [HKCategorySample] {
        try await HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(id), predicate: Self.range(from, to))],
            sortDescriptors: [SortDescriptor(\.startDate)]
        ).result(for: store)
    }

    /// Filtering on the start date puts every sample in exactly one chunk.
    private static func range(_ from: Date, _ to: Date) -> NSPredicate {
        HKQuery.predicateForSamples(withStart: from, end: to, options: .strictStartDate)
    }

    /// 30-day chunks keep a year of heart-rate samples from being loaded at once.
    private static func months(_ start: Date, _ end: Date) -> [(Date, Date)] {
        stride(from: start.timeIntervalSince1970, to: end.timeIntervalSince1970, by: 30 * 86_400).map {
            (Date(timeIntervalSince1970: $0), min(end, Date(timeIntervalSince1970: $0 + 30 * 86_400)))
        }
    }

    private static func source(_ s: HKSample) -> SampleSource {
        let r = s.sourceRevision, v = r.operatingSystemVersion
        return SampleSource(bundleId: r.source.bundleIdentifier, deviceModel: r.productType ?? "",
                            osVersion: "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)")
    }

    private static func zone(_ s: HKSample) -> String? { s.metadata?[HKMetadataKeyTimeZone] as? String }

    private static func stage(_ value: Int) -> SleepStage? {
        switch HKCategoryValueSleepAnalysis(rawValue: value) {
        case .inBed: .inBed
        case .awake: .awake
        case .asleepCore: .core
        case .asleepDeep: .deep
        case .asleepREM: .rem
        case .asleepUnspecified: .unspecified
        default: nil
        }
    }
}
