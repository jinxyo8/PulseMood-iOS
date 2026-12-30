import Foundation

/// Made-up history for tests, the simulator and the command-line tool.
/// The same seed always gives the same data. No real person's readings are involved.
public enum SyntheticData {
    struct Random: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {   // SplitMix64
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func unit() -> Double { Double(next() >> 11) / 9_007_199_254_740_992 }
        mutating func uniform(_ a: Double, _ b: Double) -> Double { a + (b - a) * unit() }
        mutating func normal(_ mean: Double, _ sd: Double) -> Double {
            mean + sd * (-2 * log(max(unit(), 1e-300))).squareRoot() * cos(2 * .pi * unit())
        }
        mutating func uuid() -> UUID {
            let a = next(), b = next()
            func byte(_ v: UInt64, _ i: UInt64) -> UInt8 { UInt8(truncatingIfNeeded: v >> (8 * i)) }
            return UUID(uuid: (byte(a, 0), byte(a, 1), byte(a, 2), byte(a, 3), byte(a, 4), byte(a, 5), byte(a, 6), byte(a, 7),
                               byte(b, 0), byte(b, 1), byte(b, 2), byte(b, 3), byte(b, 4), byte(b, 5), byte(b, 6), byte(b, 7)))
        }
    }

    /// `endingAt` should be a local midnight. Nights are worn about 88% of the time.
    public static func snapshot(days: Int, endingAt end: Date, timeZoneId: String = "UTC", seed: UInt64 = 1) -> HealthSnapshot {
        var r = Random(state: seed)
        let start = end.addingTimeInterval(-Double(days) * 86400)
        let phone = SampleSource(bundleId: "com.apple.health.phone", deviceModel: "iPhone17,1", osVersion: "26.0")
        var out = HealthSnapshot(windowStart: start, windowEnd: end, defaultTimeZoneId: timeZoneId)

        func add(_ m: MetricType, _ v: Double, _ s: Date, _ e: Date? = nil, _ src: SampleSource) {
            guard s >= start, (e ?? s) <= end else { return }
            out.quantities.append(.init(id: r.uuid(), metric: m, value: v, start: s, end: e, source: src))
        }

        for day in 0..<days {
            let midnight = start.addingTimeInterval(Double(day) * 86400)
            let watch = SampleSource(bundleId: "com.apple.health.watch", deviceModel: "Watch7,5",
                                     osVersion: day < days * 2 / 3 ? "11.5" : "26.0")
            let onset = midnight.addingTimeInterval(r.normal(-0.3, 0.6) * 3600)
            let wake = onset.addingTimeInterval(min(9.5, max(5, r.normal(7.2, 0.7))) * 3600)
            let nextOnset = midnight.addingTimeInterval(23.5 * 3600)
            let wornAtNight = r.unit() < 0.88
            let recovery = r.normal(0, 0.15)
            var workoutEnd: Date?

            if day % 3 == 1 {
                let s = midnight.addingTimeInterval(r.uniform(16.5, 18.5) * 3600)
                let e = s.addingTimeInterval(r.uniform(30, 60) * 60)
                out.workouts.append(.init(id: r.uuid(), activity: "running", start: s, end: e, source: watch))
                workoutEnd = e
            }
            if day % 7 == 3 {
                let s = midnight.addingTimeInterval(13 * 3600)
                out.mindful.append(.init(id: r.uuid(), start: s, end: s.addingTimeInterval(600), source: watch))
                add(.hrvSDNN, 95, s.addingTimeInterval(300), s.addingTimeInterval(360), watch)
            }

            func hrv(_ t: Date, _ base: Double) {
                var ln = log(base) + recovery + r.normal(0, 0.22)
                if let w = workoutEnd, t > w { ln -= 0.7 * exp(-t.timeIntervalSince(w) / (30 * 60)) }
                add(.hrvSDNN, exp(ln), t, t.addingTimeInterval(60), watch)
            }

            if wornAtNight, onset >= start {
                var t = onset, i = 0
                let stages: [SleepStage] = [.core, .deep, .core, .rem, .awake]
                while t < wake {
                    let stage = stages[i % 5]
                    let e = min(wake, t.addingTimeInterval(stage == .awake ? 240 : r.uniform(15, 35) * 60))
                    out.sleep.append(.init(id: r.uuid(), stage: stage, start: t, end: e, source: watch, timeZoneId: timeZoneId))
                    t = e
                    i += 1
                }
                out.sleep.append(.init(id: r.uuid(), stage: .inBed, start: onset, end: wake, source: phone))
                t = onset.addingTimeInterval(r.uniform(10, 60) * 60)
                while t < wake { hrv(t, 52); t += r.uniform(60, 150) * 60 }
                t = onset
                while t < wake { add(.heartRate, r.normal(54 - recovery * 10, 2.5), t, nil, watch); t += r.uniform(240, 480) }
                add(.wristTemperature, r.normal(35.4, 0.2), onset, wake, watch)
                t = onset
                while t < wake { add(.respiratoryRate, r.normal(14.5, 0.6), t, nil, watch); t += 1800 }
            }
            var t = wake.addingTimeInterval(r.uniform(5, 60) * 60)
            while t < nextOnset { hrv(t, 42); t += r.uniform(80, 300) * 60 }
            t = wake
            while t < nextOnset { add(.heartRate, r.normal(70, 6), t, nil, watch); t += r.uniform(240, 480) }
            // Two devices count the same steps, so deduplication has real work to do.
            t = wake
            while t < nextOnset {
                let e = t.addingTimeInterval(600)
                if r.unit() < 0.4 {
                    let n = r.uniform(20, 700).rounded()
                    add(.stepCount, n, t, e, watch)
                    add(.stepCount, (n * 0.95).rounded(), t.addingTimeInterval(20), e, phone)
                }
                t = e
            }
            add(.restingHeartRate, r.normal(57 - recovery * 8, 1.5).rounded(), midnight.addingTimeInterval(60), midnight.addingTimeInterval(86000), watch)
        }
        return out
    }
}

extension SyntheticData {
    /// A year as the on-device record would hold it. The record began 200 days ago, and resting heart rate
    /// is 5 higher in the last 45 days, so that there is a change to note.
    public static func history(on now: Date, zone: TimeZone) -> RecordHistory {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        // Up to tonight. What lies after this moment hasn't been seen yet, so it isn't used.
        let end = calendar.dateInterval(of: .day, for: now)!.end, began = end.addingTimeInterval(-200 * 86_400)
        let used = Set(Signal.allCases.flatMap(\.inputs)), risen = end.addingTimeInterval(-45 * 86_400)
        let entries = snapshot(days: 365, endingAt: end, timeZoneId: zone.identifier).records.filter { used.contains($0.metric) }.map { r in
            var record = r
            if r.metric == .restingHeartRate, r.start >= risen { record.value = r.value.map { $0 + 5 } }
            return SampleLedger.Entry(record: record, firstObservedAt: max(began, r.end.addingTimeInterval(600)))
        }
        return RecordHistory(info: RecordInfo(startedAt: began, lastSync: now), entries: entries, settings: [
            .init(name: .timeZone, value: zone.identifier, date: began), .init(name: .firstImport, value: "done", date: began),
        ])
    }
}

extension HealthSnapshot {
    /// The same history as if these types had never been shared. For tests and the simulator.
    public func removing(_ metrics: Set<MetricType>) -> HealthSnapshot {
        var out = self
        out.quantities.removeAll { metrics.contains($0.metric) }
        if metrics.contains(.sleepAnalysis) { out.sleep = [] }
        if metrics.contains(.workouts) { out.workouts = [] }
        if metrics.contains(.mindfulSession) { out.mindful = [] }
        return out
    }
}
