import Foundation
import PulseMoodCore

// Runs the shipped detector on made-up histories and writes the results as JSON.
// swift run -c release pulsemood-simulation <seed> > results.json
// The protocol and the targets were fixed before the first run: docs/algorithms/gradual-change.md.
// With "recovery" before the seed, it runs the simulation in Recovery.swift instead.

// MARK: Made-up numbers

struct Random: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func uniform() -> Double { (Double(next() >> 11) + 0.5) / 9_007_199_254_740_992 }
    mutating func normal() -> Double { (-2 * log(uniform())).squareRoot() * cos(2 * .pi * uniform()) }
    /// Student's t with five degrees of freedom, scaled to a variance of one.
    mutating func heavy() -> Double {
        let chi = (0..<5).reduce(0.0) { sum, _ in let n = normal(); return sum + n * n }
        return normal() / (chi / 5).squareRoot() * (3.0 / 5).squareRoot()
    }
}

/// How each night differs from the usual, in spreads. Day 0 is the first of 455, day 180 the start of a change.
let days = 455, scored = 90..<455, onset = 180, window = 120, histories = 2000

enum Shape: Hashable {
    case none, step(Double), ramp(Double), disturbance(Int), weekly(Double), watch(Double)

    func value(_ day: Int) -> Double {
        switch self {
        case .none: 0
        case .step(let s), .watch(let s): day >= onset ? s : 0
        case .ramp(let s): s * min(1, max(0, Double(day - onset) / 60))
        case .disturbance(let length): (onset..<(onset + length)).contains(day) ? 2 : 0
        case .weekly(let s): day % 7 < 2 ? s : 0
        }
    }
    var name: String {
        switch self {
        case .none: "stationary"
        case .step(let s): "step \(s)"
        case .ramp(let s): "ramp \(s)"
        case .disturbance(let d): "disturbance \(d) days"
        case .weekly(let s): "weekly \(s)"
        case .watch(let s): "watch \(s)"
        }
    }
}

enum Gaps: String { case none, tenth = "10%", third = "30%", blocks = "7 days a month" }

struct Scenario {
    var shape: Shape
    var correlation: Double
    var isHeavy = false
    var gaps = Gaps.tenth
}

/// A stationary row with this correlation from night to night and a variance of one.
func noise(_ s: Scenario, _ random: inout Random) -> [Double] {
    let warmUp = 200
    var x = 0.0, out: [Double] = []
    for i in 0..<(days + warmUp) {
        x = s.correlation * x + (1 - s.correlation * s.correlation).squareRoot() * (s.isHeavy ? random.heavy() : random.normal())
        if i >= warmUp { out.append(x) }
    }
    return out
}

func remove(_ x: [Double], _ gaps: Gaps, _ random: inout Random) -> [Double?] {
    var out = x.map(Optional.some)
    switch gaps {
    case .none: break
    case .tenth, .third:
        let share = gaps == .tenth ? 0.1 : 0.3
        for i in out.indices where random.uniform() < share { out[i] = nil }
    case .blocks:
        for month in stride(from: 0, to: days, by: 30) {
            let start = month + Int(random.uniform() * 23)
            for i in start..<(start + 7) where i < days { out[i] = nil }
        }
    }
    return out
}

// MARK: Running the detector

struct Variant: Hashable { var limit: Double; var policy: ChangeParameters.GapPolicy }
let limits = [0.75, 0.9, 1.0]
let variants = limits.flatMap { l in ChangeParameters.GapPolicy.allCases.map { Variant(limit: l, policy: $0) } }

/// Notes on the scored days for each variant, and how many of those days could be judged.
/// All variants see the same numbers, so their differences aren't chance.
func run(_ x: [Double?]) -> (notes: [[ChangeDetector.Note]], assessed: Int) {
    var detectors = variants.map { v in
        var p = ChangeParameters()
        (p.limit, p.gapPolicy) = (v.limit, v.policy)
        return ChangeDetector(p)
    }
    var notes = variants.map { _ in [ChangeDetector.Note]() }, assessed = 0
    for day in scored {
        let shift = ChangeDetector.shift(x, at: day) { RobustScale($0) }
        if shift != nil { assessed += 1 }
        for i in detectors.indices { if let note = detectors[i].add(shift, on: day) { notes[i].append(note) } }
    }
    return (notes, assessed)
}

func seed(_ parts: Int...) -> Random {
    var random = Random(state: 0)
    for part in parts { random = Random(state: random.next() ^ UInt64(bitPattern: Int64(part))) }
    return random
}

final class Box<T>: @unchecked Sendable {
    var values: [T?]
    let lock = NSLock()
    init(_ count: Int) { values = .init(repeating: nil, count: count) }
}

/// The same work on every core, with the results in order.
func parallel<T: Sendable>(_ count: Int, _ work: @escaping @Sendable (Int) -> T) -> [T] {
    let box = Box<T>(count)
    DispatchQueue.concurrentPerform(iterations: count) { i in
        let value = work(i)
        box.lock.withLock { box.values[i] = value }
    }
    return box.values.map { $0! }
}

// MARK: Numbers for the report

/// Written as [value, low, high], where the last two are the 95% interval.
struct Estimate: Encodable {
    var value: Double
    var low: Double
    var high: Double
    func encode(to encoder: any Encoder) throws {
        var list = encoder.unkeyedContainer()
        for x in [value, low, high] { try list.encode((x * 10_000).rounded() / 10_000) }
    }
}

/// Histories are independent, the days in one aren't. So one history is one observation.
func mean(_ x: [Double]) -> Estimate {
    let m = x.reduce(0, +) / Double(x.count)
    let variance = x.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(x.count - 1)
    let e = 1.96 * (variance / Double(x.count)).squareRoot()
    return .init(value: m, low: max(0, m - e), high: m + e)
}
/// Wilson interval.
func share(_ x: [Bool]) -> Estimate {
    let n = Double(x.count), p = Double(x.count { $0 }) / n, z = 1.96
    let middle = (p + z * z / (2 * n)) / (1 + z * z / n)
    let e = z / (1 + z * z / n) * (p * (1 - p) / n + z * z / (4 * n * n)).squareRoot()
    return .init(value: p, low: max(0, middle - e), high: min(1, middle + e))
}
/// Interval from the order of the values.
func quantile(_ x: [Double], _ q: Double) -> Estimate? {
    guard x.count >= 10 else { return nil }
    let s = x.sorted(), n = Double(s.count), e = 1.96 * (n * q * (1 - q)).squareRoot()
    return .init(value: Stats.quantile(s, q)!, low: s[max(0, Int(n * q - e))], high: s[min(s.count - 1, Int((n * q + e).rounded(.up)))])
}

struct Row: Encodable {
    var scenario: String
    var correlation: Double
    var noise: String
    var missing: String
    var limit: Double
    var policy: String
    /// All notes on the 365 scored days.
    var notesPerYear: Estimate
    var anyNote: Estimate
    var assessedDays: Estimate
    // For a change: the first note in its direction within 120 days, and any the other way in that time.
    var found: Estimate?
    var delayMedian: Estimate?
    var delay90: Estimate?
    var opposite: Estimate?
    /// The same change noted twice or more in that time.
    var repeated: Estimate?
    // For a disturbance: a note during it or in the 90 days after, and one the other way until the end.
    var transient: Estimate?
    var rebound: Estimate?
    // For a new watch: how many notes in 120 days have both watches in their 90 days.
    var withBothWatches: Estimate?
}

func rows(_ s: Scenario, _ index: Int, _ seedSet: Int) -> [Row] {
    let results = parallel(histories) { h in
        var random = seed(seedSet, index, h)
        let x = noise(s, &random).enumerated().map { $1 + s.shape.value($0) }
        return run(remove(x, s.gaps, &random))
    }
    let assessed = mean(results.map { Double($0.assessed) / Double(scored.count) })
    return variants.enumerated().map { v, variant in
        let notes = results.map { $0.notes[v] }
        var row = Row(scenario: s.shape.name, correlation: s.correlation, noise: s.isHeavy ? "heavy" : "normal", missing: s.gaps.rawValue,
                      limit: variant.limit, policy: variant.policy.rawValue, notesPerYear: mean(notes.map { Double($0.count) }),
                      anyNote: share(notes.map { !$0.isEmpty }), assessedDays: assessed)
        func first(_ n: [ChangeDetector.Note], rise: Bool, _ range: ClosedRange<Int>) -> Int? {
            n.first { $0.isRise == rise && range.contains($0.day) }?.day
        }
        let after = onset...(onset + window)
        switch s.shape {
        case .step, .ramp, .watch:
            let delays = notes.map { first($0, rise: true, after).map { Double($0 - onset) } }
            row.found = share(delays.map { $0 != nil })
            row.delayMedian = quantile(delays.compactMap { $0 }, 0.5)
            row.delay90 = quantile(delays.compactMap { $0 }, 0.9)
            row.opposite = share(notes.map { first($0, rise: false, after) != nil })
            row.repeated = share(notes.map { $0.count { $0.isRise && after.contains($0.day) } > 1 })
            if case .watch = s.shape {
                let near = notes.flatMap { $0.filter { after.contains($0.day) } }
                if near.count >= 10 { row.withBothWatches = share(near.map { $0.day >= onset && $0.day - 89 < onset }) }
            }
        case .disturbance(let length):
            row.transient = share(notes.map { first($0, rise: true, onset...(onset + length + 90)) != nil })
            row.rebound = share(notes.map { first($0, rise: false, (onset + length)...(days - 1)) != nil })
        case .none, .weekly: break
        }
        return row
    }
}

/// Four signals together. Notes at most 14 days apart count as one episode.
struct JointRow: Encodable {
    var scenario: String
    var correlation: Double
    var limit: Double
    var episodesPerYear: Estimate
    var anyNote: Estimate
}

func jointRows(_ name: String, _ correlation: Double, shared: Double, disturbance: Bool, _ index: Int, _ seedSet: Int) -> [JointRow] {
    let results = parallel(histories) { h -> [[ChangeDetector.Note]] in
        var random = seed(seedSet, 10_000 + index, h)
        let s = Scenario(shape: disturbance ? .disturbance(14) : .none, correlation: correlation)
        let common = noise(s, &random)
        var all = variants.map { _ in [ChangeDetector.Note]() }
        for _ in 0..<4 {
            let own = noise(s, &random)
            let x = own.indices.map { shared.squareRoot() * common[$0] + (1 - shared).squareRoot() * own[$0] + s.shape.value($0) }
            for (i, notes) in run(remove(x, s.gaps, &random)).notes.enumerated() { all[i] += notes }
        }
        return all
    }
    return variants.enumerated().filter { $1.policy == .pause }.map { v, variant in
        let episodes = results.map { r -> Double in
            let days = r[v].map(\.day).sorted()
            return Double(days.isEmpty ? 0 : 1 + zip(days, days.dropFirst()).count { $1 - $0 > 14 })
        }
        return JointRow(scenario: name, correlation: correlation, limit: variant.limit, episodesPerYear: mean(episodes),
                        anyNote: share(episodes.map { $0 > 0 }))
    }
}

// MARK: The protocol

if CommandLine.arguments.dropFirst().first == "recovery" {
    let numbers = CommandLine.arguments.dropFirst(2)
    try recoverySimulation(seed: numbers.first.flatMap { Int($0) } ?? 1, added: numbers.dropFirst().first.flatMap { Double($0) })
    exit(0)
}
if let i = CommandLine.arguments.firstIndex(of: "suggestions") {
    try suggestionSimulation(seed: CommandLine.arguments.dropFirst(i + 1).first.flatMap { Int($0) } ?? 1)
    exit(0)
}

let correlations = [0, 0.3, 0.6], sizes = [0.5, 1, 1.5, 2]
var scenarios: [Scenario] = []
for heavy in [false, true] { for c in correlations { for g in [Gaps.none, .tenth, .third, .blocks] {
    scenarios.append(.init(shape: .none, correlation: c, isHeavy: heavy, gaps: g))
} } }
for shape in sizes.map(Shape.step) + sizes.map(Shape.ramp) {
    for c in correlations { scenarios.append(.init(shape: shape, correlation: c)) }
    scenarios.append(.init(shape: shape, correlation: 0.3, isHeavy: true))
    for g in [Gaps.none, .third, .blocks] { scenarios.append(.init(shape: shape, correlation: 0.3, gaps: g)) }
}
for shape in [7, 14, 21].map(Shape.disturbance) + [0.5, 1].map(Shape.weekly) + [0, 0.5, 1, 1.5].map(Shape.watch) {
    for c in correlations { scenarios.append(.init(shape: shape, correlation: c)) }
}

struct Gate: Encodable { var target: String; var limit: Double; var value: Double; var isMet: Bool }
struct Check: Encodable { var variance: Double; var correlation: Double; var asked: Double; var noise: String }
struct Report: Encodable {
    var seed: Int
    var histories: Int
    var parameterVersion: String
    var checks: [Check]
    var gates: [Gate]
    /// The smallest limit that meets every target. Null if none does.
    var selected: Double?
    var rows: [Row]
    var joint: [JointRow]
}

let seedSet = CommandLine.arguments.dropFirst().first.flatMap { Int($0) } ?? 1
var all: [Row] = []
for (i, s) in scenarios.enumerated() {
    all += rows(s, i, seedSet)
    FileHandle.standardError.write(Data("\(i + 1) of \(scenarios.count): \(s.shape.name)\n".utf8))
}
var joint: [JointRow] = []
for (i, c) in [0.3, 0.6].enumerated() {
    joint += jointRows("independent", c, shared: 0, disturbance: false, 3 * i, seedSet)
    joint += jointRows("half shared", c, shared: 0.5, disturbance: false, 3 * i + 1, seedSet)
    joint += jointRows("half shared, disturbance 14 days", c, shared: 0.5, disturbance: true, 3 * i + 2, seedSet)
}

@MainActor func find(_ scenario: String, _ c: Double, _ missing: Gaps, _ limit: Double) -> Row {
    all.first { $0.scenario == scenario && $0.correlation == c && $0.noise == "normal" && $0.missing == missing.rawValue
        && $0.limit == limit && $0.policy == "pause" }!
}
var gates: [Gate] = []
for limit in limits {
    for (c, most) in [(0, 0.15), (0.3, 0.25), (0.6, 0.75)] {
        for g in [Gaps.none, .tenth] {
            let v = find("stationary", c, g, limit).notesPerYear.value
            gates.append(.init(target: "false notes, correlation \(c), missing \(g.rawValue), at most \(most)", limit: limit, value: v, isMet: v <= most))
        }
    }
    let ramp = find("ramp 1.5", 0.3, .tenth, limit).found!.value, step = find("step 2.0", 0.3, .tenth, limit)
    gates.append(.init(target: "ramp 1.5 found, at least 0.65", limit: limit, value: ramp, isMet: ramp >= 0.65))
    gates.append(.init(target: "step 2 found, at least 0.85", limit: limit, value: step.found!.value, isMet: step.found!.value >= 0.85))
    let delay = step.delayMedian?.value ?? .infinity
    gates.append(.init(target: "step 2 median delay, at most 45 days", limit: limit, value: delay, isMet: delay <= 45))
}
let checks = [false, true].flatMap { heavy in
    correlations.map { c -> Check in
        let x = parallel(histories) { h in
            var random = seed(seedSet, 20_000, h)
            return noise(.init(shape: .none, correlation: c, isHeavy: heavy), &random)
        }
        let n = Double(histories * days)
        return Check(variance: x.joined().reduce(0) { $0 + $1 * $1 } / n,
                     correlation: x.reduce(0) { $0 + zip($1, $1.dropFirst()).reduce(0) { $0 + $1.0 * $1.1 } } / (n - Double(histories)),
                     asked: c, noise: heavy ? "heavy" : "normal")
    }
}
let encoder = JSONEncoder()
encoder.outputFormatting = .sortedKeys
let report = Report(seed: seedSet, histories: histories, parameterVersion: ChangeParameters().version, checks: checks, gates: gates,
                    selected: limits.first { l in gates.filter { $0.limit == l }.allSatisfy(\.isMet) }, rows: all, joint: joint)
// One row per line, so that two runs are easy to compare.
print(String(decoding: try encoder.encode(report), as: UTF8.self).replacing("},{", with: "},\n{"))
