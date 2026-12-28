import Foundation
@testable import PulseMoodCore

let watch = SampleSource(bundleId: "com.apple.health.A", deviceModel: "Watch7,5", osVersion: "26.0")
let oldWatch = SampleSource(bundleId: "com.apple.health.B", deviceModel: "Watch4,1", osVersion: "10.0")
let phone = SampleSource(bundleId: "com.apple.health.C", deviceModel: "iPhone17,1", osVersion: "26.0")
let thirdParty = SampleSource(bundleId: "com.example.tracker", deviceModel: "Watch7,5", osVersion: "26.0")

let utc = TimeZone(identifier: "UTC")!

/// "2026-03-01 08:00" in the given zone.
func at(_ text: String, _ zone: String = "UTC") -> Date {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(identifier: zone)
    f.dateFormat = "yyyy-MM-dd HH:mm"
    return f.date(from: text)!
}

func minutes(_ m: Double) -> TimeInterval { m * 60 }

func q(_ m: MetricType, _ v: Double, _ start: Date, _ end: Date? = nil, _ source: SampleSource = watch) -> QuantitySample {
    .init(metric: m, value: v, start: start, end: end, source: source)
}

func night(_ from: Date, _ to: Date, stage: SleepStage = .core, zone: String? = nil, source: SampleSource = watch) -> SleepSegment {
    .init(stage: stage, start: from, end: to, source: source, timeZoneId: zone)
}

func window(_ from: String, _ to: String, zone: String = "UTC") -> HealthSnapshot {
    .init(windowStart: at(from, zone), windowEnd: at(to, zone), defaultTimeZoneId: zone)
}

/// No NaN or infinity anywhere: JSONEncoder throws on them.
func isFinite(_ r: AuditReport) -> Bool { (try? r.jsonData()) != nil }
