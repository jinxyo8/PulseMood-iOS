#if DEBUG && targetEnvironment(simulator)
import Foundation
import PulseMoodCore

/// Stands in for HealthKit in the button tests, because a simulated iPhone has no Health history and
/// can't change access halfway. `-fakeReads full,none,partial` answers the first read with
/// made-up history, the second with nothing, and so on. Not compiled into builds for a real iPhone.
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
        case "error": throw Interrupted()
        default: return full
        }
    }
}
#endif
