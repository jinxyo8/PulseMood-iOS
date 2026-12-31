import Foundation

/// A night made of numbers instead of readings. Only for simulations: everything that comes after it is the shipped code.
package struct MadeUpNight: Sendable {
    /// Milliseconds, beats per minute and minutes. Nil: there was no night.
    package var values: (hrv: Double, heartRate: Double, sleep: Double)?
    /// Too few HRV readings to rely on.
    package var isThin = false
    package var watch = "watch-1"

    package init(_ values: (hrv: Double, heartRate: Double, sleep: Double)?) { self.values = values }
}

extension DailyValues {
    /// One night a day from day 0 on, with 90 empty days in front, so that every window exists.
    package static func madeUp(_ nights: [MadeUpNight]) -> DailyValues {
        let empty = [MadeUpNight](repeating: .init(nil), count: 90)
        return DailyValues(.rebuilt, asOf: .distantFuture, values: (empty + nights).enumerated().flatMap { i, night in
            Signal.allCases.map { s in
                let x: Double? = switch s {
                case .overnightHRV: night.values?.hrv
                case .sleepingHeartRate: night.values?.heartRate
                case .sleepDuration: night.values?.sleep
                case .restingHeartRate, .sleepRegularity: nil
                }
                return DailyValue(signal: s, day: LocalDay(number: i - 90), value: x, missing: x == nil ? .noSleep : nil, isIncomplete: false,
                                  used: s == .overnightHRV && night.isThin ? 2 : 60, excluded: 0, sources: [night.watch],
                                  watch: .init(chosen: nil, inUse: night.watch), timeZoneId: "UTC", isTimeZoneCertain: true,
                                  utcOffset: 0, hasSleepStages: true, coveredQuarters: 4)
            }
        })
    }
}

extension Assessments {
    package static func madeUp(_ nights: [MadeUpNight], days: ClosedRange<Int>) -> Assessments {
        .init(.init(.madeUp(nights), LocalDay(number: days.lowerBound)...LocalDay(number: days.upperBound), .init()))
    }
}
