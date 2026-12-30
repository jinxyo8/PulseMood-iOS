import Foundation
import PulseMoodCore

// How often the app would suggest a minute of breathing on made-up nights. It uses the nights of the recovery simulation.
// swift run -c release pulsemood-simulation suggestions <seed> > results.json
// The scenarios were fixed before the first run: docs/algorithms/breathing-and-reminders.md.

private struct SuggestionRow: Encodable {
    var scenario: String
    var correlation: Double
    var noise: String
    var missing: Double
    /// How many of the three nights have to be "less than usual".
    var needed: Int
    /// Of all nights.
    var eligible: Estimate
    /// Of the eligible nights, before the pause and the limit.
    var candidates: Estimate
    /// Per 30 days.
    var suggestions: Estimate
    /// Of the histories, those without any suggestion.
    var without: Double
    /// Of the complete spells of seven worse nights, those with a suggestion on one of their days or the day after.
    var spells: Estimate?
}

private struct SuggestionReport: Encodable {
    var seed: Int
    var histories: Int
    var parameterVersion: String
    var limit: Double
    var rows: [SuggestionRow]
}

func suggestionSimulation(seed seedSet: Int) throws {
    let worse = RecoveryEffect(hrv: -1.5, heart: -1.5), muchWorse = RecoveryEffect(hrv: -2.5, heart: -2.5)
    let scenarios: [(s: RecoveryScenario, days: Range<Int>)] = [
        (.init(name: "nothing changes", correlation: 0), scoredDays),
        (.init(name: "nothing changes"), scoredDays),
        (.init(name: "nothing changes", correlation: 0.6), scoredDays),
        (.init(name: "nothing changes", isHeavy: true), scoredDays),
        (.init(name: "nothing changes", missing: 0, thin: 0), scoredDays),
        (.init(name: "nothing changes", missing: 0.3), scoredDays),
        (.init(name: "seven worse nights in 60, 1.5", kind: .spells(worse)), scoredDays),
        (.init(name: "seven worse nights in 60, 2.5", kind: .spells(muchWorse)), scoredDays),
        (.init(name: "slowly worse by 1.5, during", kind: .drift(-1.5, after: false)), start..<start + 60),
        (.init(name: "slowly worse by 1.5, 60 days after", kind: .drift(-1.5, after: true)), start + 60..<start + 120),
    ]
    let first = LocalDay(number: scoredDays.lowerBound), last = LocalDay(number: length - 1)
    var rows: [SuggestionRow] = []
    for (index, (s, days)) in scenarios.enumerated() {
        let years = parallel(recoveryHistories) { h in
            var random = seed(seedSet, 30_000 + index, h)
            let all = Assessments.madeUp(madeUpNights(s, &random).nights, days: scoredDays.lowerBound...length - 1)
            return (first.number...last.number).map { n in
                let night = OvernightRecovery(all, LocalDay(number: n))!
                return (state: night.state, certainty: night.certainty)
            }
        }
        for rule in [SuggestionRule.proposed, .stricter] {
            // The pause and the limit run over the whole year, also where only a part of it is counted.
            let counts = years.map { SuggestionCount(rule, $0, first: first, counting: first...last) }
            let suggested = counts.map { $0.suggestions.map(\.number) }
            var spells: Estimate?
            if case .spells = s.kind {
                let starts = stride(from: 0, to: length, by: 60).filter { $0 >= scoredDays.lowerBound && $0 + 7 < length }
                spells = mean(suggested.map { d in Double(starts.count { s in d.contains { (s...s + 7).contains($0) } }) / Double(starts.count) })
            }
            rows.append(.init(scenario: s.name, correlation: s.correlation, noise: s.isHeavy ? "heavy" : "normal", missing: s.missing, needed: rule.needed,
                              eligible: mean(counts.map { Double($0.eligible) / Double($0.total) }),
                              candidates: mean(counts.map { Double($0.candidates) / Double(max(1, $0.eligible)) }),
                              suggestions: mean(suggested.map { Double($0.count(where: days.contains)) * 30 / Double(days.count) }),
                              without: Double(suggested.count { !$0.contains(where: days.contains) }) / Double(suggested.count), spells: spells))
        }
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let report = SuggestionReport(seed: seedSet, histories: recoveryHistories, parameterVersion: RecoveryParameters().version, limit: RecoveryParameters().limit, rows: rows)
    print(String(decoding: try encoder.encode(report), as: UTF8.self).replacing("},{", with: "},\n{"))
}
