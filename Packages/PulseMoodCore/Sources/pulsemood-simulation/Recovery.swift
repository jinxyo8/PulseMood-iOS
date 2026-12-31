import Foundation
import PulseMoodCore

// How often each recovery result appears on made-up nights, with the shipped rules from the daily values on.
// swift run -c release pulsemood-simulation recovery <seed> > results.json
// With a limit after the seed, the same nights are judged by that limit alone.
// The scenarios were fixed before the first run that counts: docs/algorithms/overnight-recovery.md.

/// Something that really changes, in spreads. A minus is a worse night: lower HRV, a higher heart rate or shorter sleep.
struct RecoveryEffect: Sendable {
    var hrv = 0.0, heart = 0.0, sleep = 0.0
}

struct RecoveryScenario: Sendable {
    enum Kind: Sendable {
        case nothing
        /// Every 15th night is different, and only those are counted.
        case nights(RecoveryEffect)
        /// Seven nights in every 60, all counted.
        case spells(RecoveryEffect)
        /// Everything gets worse by this over 60 days and stays there. Counted while it falls, or in the 60 days after.
        case drift(Double, after: Bool)
        /// Another watch that reads HRV this much higher. Counted in its first 30 days, or the 60 after.
        case watch(Double, after: Bool)
    }
    var name: String
    var kind = Kind.nothing
    /// How much a good HRV goes with a good heart rate, and how much one night resembles the one before.
    var coupling = 0.5, correlation = 0.3
    var isHeavy = false
    var missing = 0.1, thin = 0.05
}

let length = 365, scoredDays = 90..<365, start = 180, recoveryHistories = 200
private let plannedLimits = [0.67, 1.0, 1.5]

private struct RecoveryRow: Encodable {
    var scenario: String
    var coupling: Double
    var correlation: Double
    var noise: String
    var missing: Double
    var limit: Double
    /// Of all counted nights that have a value.
    var enoughData: Estimate
    /// Of the nights that could be judged.
    var states: [String: Estimate]
    var lessCertain: Estimate
    /// Of two judged nights in a row, how often the second has another result.
    var changes: Estimate?
}

/// The nights of one history, and which of them count.
func madeUpNights(_ s: RecoveryScenario, _ random: inout Random) -> (nights: [MadeUpNight], counted: [Int]) {
    // Correlated normal or heavy-tailed numbers. Sleep goes only a little with the others.
    let a = s.coupling, b = 0.2, c = (1 - a * a).squareRoot(), d = b * (1 - a) / c, e = (1 - b * b - d * d).squareRoot()
    var x = [0.0, 0, 0], nights: [MadeUpNight] = [], counted: [Int] = []
    let q = (1 - s.correlation * s.correlation).squareRoot()
    for i in -100..<length {
        let n = (0..<3).map { _ in s.isHeavy ? random.heavy() : random.normal() }
        let new = [n[0], a * n[0] + c * n[1], b * n[0] + d * n[1] + e * n[2]]
        for k in 0..<3 { x[k] = s.correlation * x[k] + q * new[k] }
        guard i >= 0 else { continue }
        var effect = RecoveryEffect(), isCounted = scoredDays.contains(i), watch = "watch-1"
        switch s.kind {
        case .nothing: break
        case .nights(let f): if i % 15 == 7 { effect = f } else { isCounted = false }
        case .spells(let f): if i % 60 < 7 { effect = f } else { isCounted = false }
        case .drift(let size, let after):
            let part = min(1, max(0, Double(i - start) / 60))
            effect = .init(hrv: size * part, heart: size * part, sleep: 0)
            isCounted = (after ? start + 60..<start + 120 : start..<start + 60).contains(i)
        case .watch(let size, let after):
            if i >= start { effect.hrv = size; watch = "watch-2" }
            isCounted = (after ? start + 30..<start + 90 : start..<start + 30).contains(i)
        }
        // ln of the HRV, and a heart rate that is lower when the night is better.
        var night = MadeUpNight((hrv: exp(3.8 + 0.2 * (x[0] + effect.hrv)), heartRate: 56 - 3 * (x[1] + effect.heart), sleep: 430 + 45 * (x[2] + effect.sleep)))
        night.watch = watch
        night.isThin = random.uniform() < s.thin
        if random.uniform() < s.missing { night.values = nil }
        nights.append(night)
        if isCounted, night.values != nil { counted.append(i) }
    }
    return (nights, counted)
}

private func recoveryRows(_ s: RecoveryScenario, _ index: Int, _ seedSet: Int, _ limits: [Double]) -> [RecoveryRow] {
    typealias Night = (state: OvernightRecovery.State, certainty: ConfidenceTier, follows: Bool)
    let results: [[[Night]]] = parallel(recoveryHistories) { h in
        var random = seed(seedSet, 20_000 + index, h)
        let (nights, counted) = madeUpNights(s, &random)
        let all = Assessments.madeUp(nights, days: scoredDays.lowerBound...length - 1)
        return limits.map { limit in
            var p = RecoveryParameters()
            p.limit = limit
            return counted.map { i in
                let r = OvernightRecovery(all, LocalDay(number: i), parameters: p)!
                return (r.state, r.certainty, counted.contains(i - 1))
            }
        }
    }
    return limits.indices.map { l in
        /// One history is one observation, because its nights aren't independent.
        func rate(_ top: (Night) -> Bool, of bottom: (Night) -> Bool) -> Estimate {
            mean(results.compactMap { r in
                let all = r[l].filter(bottom)
                return all.isEmpty ? nil : Double(all.count(where: top)) / Double(all.count)
            })
        }
        func isJudged(_ n: Night) -> Bool { n.state != .notEnoughData }
        let pairs = results.map { r in zip(r[l], r[l].dropFirst()).filter { $1.follows && isJudged($0) && isJudged($1) } }.filter { !$0.isEmpty }
        let isInARow = switch s.kind { case .nights: false; default: true }
        return RecoveryRow(scenario: s.name, coupling: s.coupling, correlation: s.correlation, noise: s.isHeavy ? "heavy" : "normal", missing: s.missing,
                           limit: limits[l], enoughData: rate(isJudged, of: { _ in true }),
                           states: Dictionary(uniqueKeysWithValues: OvernightRecovery.State.allCases.filter { $0 != .notEnoughData }.map { state in
                               (state.rawValue, rate({ $0.state == state }, of: isJudged))
                           }),
                           lessCertain: rate({ $0.certainty == .medium }, of: isJudged),
                           changes: isInARow ? mean(pairs.map { p in Double(p.count { $0.state != $1.state }) / Double(p.count) }) : nil)
    }
}

private struct RecoveryReport: Encodable {
    var seed: Int
    var histories: Int
    var parameterVersion: String
    /// Only in results for a limit that was added after the others had been seen.
    var addedLater: Bool?
    var rows: [RecoveryRow]
}

func recoverySimulation(seed seedSet: Int, added limit: Double?) throws {
    var scenarios: [RecoveryScenario] = []
    for a in [0, 0.5, 0.7] { for c in [0, 0.3, 0.6] { scenarios.append(.init(name: "nothing changes", coupling: a, correlation: c)) } }
    scenarios += [
        .init(name: "nothing changes", isHeavy: true),
        .init(name: "nothing changes", missing: 0, thin: 0),
        .init(name: "nothing changes", missing: 0.3),
        .init(name: "nothing changes, a third thin", thin: 0.33),
    ]
    for size in [1.0, 2, 3] {
        scenarios.append(.init(name: "worse night, \(size)", kind: .nights(.init(hrv: -size, heart: -size))))
        scenarios.append(.init(name: "better night, \(size)", kind: .nights(.init(hrv: size, heart: size))))
    }
    scenarios += [
        .init(name: "worse night, 2.0", kind: .nights(.init(hrv: -2, heart: -2)), isHeavy: true),
        .init(name: "worse night and short sleep, 2.0", kind: .nights(.init(hrv: -2, heart: -2, sleep: -2))),
        .init(name: "only HRV lower, 2.0", kind: .nights(.init(hrv: -2))),
        .init(name: "only heart rate higher, 2.0", kind: .nights(.init(heart: -2))),
        .init(name: "only short sleep, 2.0", kind: .nights(.init(sleep: -2))),
        .init(name: "only long sleep, 2.0", kind: .nights(.init(sleep: 2))),
        .init(name: "HRV lower, heart rate lower, 2.0", kind: .nights(.init(hrv: -2, heart: 2))),
        .init(name: "seven worse nights, 1.5", kind: .spells(.init(hrv: -1.5, heart: -1.5))),
        .init(name: "slowly worse by 1.5, during", kind: .drift(-1.5, after: false)),
        .init(name: "slowly worse by 1.5, 60 days after", kind: .drift(-1.5, after: true)),
        .init(name: "new watch, HRV 1.0 higher, first 30 days", kind: .watch(1, after: false)),
        .init(name: "new watch, HRV 1.0 higher, 60 days after", kind: .watch(1, after: true)),
        .init(name: "new watch, no difference, first 30 days", kind: .watch(0, after: false)),
    ]
    var rows: [RecoveryRow] = []
    for (i, s) in scenarios.enumerated() {
        rows += recoveryRows(s, i, seedSet, limit.map { [$0] } ?? plannedLimits)
        FileHandle.standardError.write(Data("\(i + 1) of \(scenarios.count): \(s.name)\n".utf8))
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let report = RecoveryReport(seed: seedSet, histories: recoveryHistories, parameterVersion: RecoveryParameters().version, addedLater: limit == nil ? nil : true, rows: rows)
    // One row per line, so that two runs are easy to compare.
    print(String(decoding: try encoder.encode(report), as: UTF8.self).replacing("},{", with: "},\n{"))
}
