import Foundation
import Testing
@testable import PulseMoodCore

@Suite struct ExplanationTests {
    static let full = AuditEngine.run(SyntheticData.snapshot(days: 120, endingAt: at("2026-06-01 00:00")))
    static let empty = AuditEngine.run(window("2026-01-01 00:00", "2026-04-01 00:00"))

    private func text(_ e: Explanation) -> [String] {
        [e.title, e.what, e.yours, e.limit] + e.tips + e.terms.flatMap { [$0.name, $0.meaning] }
    }

    @Test(arguments: ExplanationTopic.allCases)
    func everyTopicIsCompleteInBothLanguages(topic: ExplanationTopic) {
        for report in [Self.full, Self.empty] {
            let en = text(.init(topic, report: report, language: .english))
            let zh = text(.init(topic, report: report, language: .chinese))
            #expect(en.count == zh.count)
            #expect((en + zh).allSatisfy { !$0.isEmpty && !$0.contains("nan") && !$0.contains("Optional(") && !$0.contains("  ") })
            let han = { (s: String) in s.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) } }
            #expect(en.allSatisfy { !han($0) })
            #expect(zh.prefix(4).allSatisfy(han))
        }
    }

    /// Describe, never diagnose.
    @Test func wordingNeverDiagnoses() {
        let banned = ["diagnos", "you have a ", "you are ill", "you are stressed", "you're stressed", "burnout", "disease",
                      "诊断", "你患", "你生病", "疾病"]
        for topic in ExplanationTopic.allCases {
            for language in ReportLanguage.allCases {
                let all = text(.init(topic, report: Self.full, language: language)).joined(separator: " ").lowercased()
                for word in banned { #expect(!all.contains(word), "\(topic): \(word)") }
            }
        }
    }

    @Test func personalLinesMatchTheReport() {
        let r = Self.full
        let sleep = r.availability.first { $0.metric == .sleepAnalysis }!
        #expect(Explanation(.sleep, report: r, language: .english).yours.contains("\(sleep.coveredDays) of \(sleep.daysInRange) days"))
        #expect(Explanation(.maturity, report: r, language: .english).yours.contains("L4"))
        #expect(Explanation(.heartRate, report: Self.empty, language: .english).yours.contains("can't tell which"))
        #expect(Explanation(.longTermTrend, report: r, language: .english).yours.contains("It needs 60 nights"))
    }

    @Test func everyRowTypeHasATopic() {
        #expect(Set(MetricType.allCases.map(ExplanationTopic.init)).count == MetricType.allCases.count)
        #expect(Set(Feature.allCases.map(ExplanationTopic.init)).count == Feature.allCases.count)
    }
}
