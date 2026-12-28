import Foundation
import Testing
@testable import PulseMoodCore

/// What happens to the saved report when a later read brings back nothing, or less.
@Suite struct SavedAuditTests {
    static let end = at("2026-06-01 00:00")
    static let full = SyntheticData.snapshot(days: 90, endingAt: end)
    static let everything = SavedAudit(full, readAt: end)
    static let lost: Set<MetricType> = [.heartRate, .workouts]

    private func report(_ s: SavedAudit) -> AuditReport { AuditEngine.run(s.snapshot, noLongerReadable: s.noLongerReadable) }
    private func row(_ f: Feature, _ s: SavedAudit) -> FeasibilityRow { report(s).feasibility.first { $0.feature == f }! }

    @Test func failedReadKeepsTheReportAndItsDate() throws {
        var kept = Self.everything
        let before = try report(kept).jsonData()
        kept.noteFailedAttempt(.noData, at: Self.end.addingTimeInterval(3600))
        #expect(kept.readAt == Self.end)
        #expect(kept.failedAttempt == .init(date: Self.end.addingTimeInterval(3600), outcome: .noData))
        #expect(try report(kept).jsonData() == before)
        // The note must outlive a restart.
        let reopened = try SavedAudit.decode(kept.encoded(), fileDate: .distantPast)
        #expect(reopened.failedAttempt == kept.failedAttempt && reopened.readAt == Self.end)
        #expect(try report(reopened).jsonData() == before)
    }

    @Test func partialReadNamesWhatIsMissingAndMixesNothing() {
        let partial = SavedAudit(Self.full.removing(Self.lost), readAt: Self.end, after: Self.everything)
        #expect(partial.noLongerReadable == [.heartRate, .workouts])
        #expect(!partial.snapshot.quantities.contains { $0.metric == .heartRate })
        #expect(partial.snapshot.workouts.isEmpty)
        let r = report(partial)
        #expect(r.noLongerReadable == [.heartRate, .workouts])
        #expect(r.partialNotice(.english).contains("Main data: Heart Rate. Other data: Workouts."))
        #expect(r.markdown(.english).contains("Partial data."))
        #expect(r.markdown(.chinese).contains("数据不完整"))
        #expect(Explanation(.reportStatus, report: r, language: .english).yours.contains("Heart Rate"))
    }

    @Test func aSecondPartialReadStillWarnsAfterARestart() throws {
        let less = Self.full.removing(Self.lost)
        let first = SavedAudit(less, readAt: Self.end, after: Self.everything)
        let reopened = try SavedAudit.decode(first.encoded(), fileDate: .distantPast)
        #expect(SavedAudit(less, readAt: Self.end, after: reopened).noLongerReadable == [.heartRate, .workouts])
    }

    /// HRV up to 25 December, then only October came back, then none.
    @Test func olderRecordsDontHideALaterLoss() throws {
        func read(_ start: String, _ hrv: String?) -> HealthSnapshot {
            var s = Self.full.removing(Set(MetricType.allCases))
            s.windowStart = at(start)
            s.windowEnd = at("2025-12-31 00:00")
            s.quantities = [q(.stepCount, 100, at("2025-12-30 09:00"))]
            if let hrv { s.quantities.append(q(.hrvSDNN, 40, at(hrv))) }
            return s
        }
        let a = SavedAudit(read("2025-10-02 00:00", "2025-12-25 08:00"), readAt: Self.end)
        let b = SavedAudit(read("2025-10-02 00:00", "2025-10-10 08:00"), readAt: Self.end, after: a)
        #expect(b.noLongerReadable.isEmpty)
        let reopened = try SavedAudit.decode(b.encoded(), fileDate: .distantPast)
        let c = SavedAudit(read("2025-11-01 00:00", nil), readAt: Self.end, after: reopened)
        #expect(c.noLongerReadable == [.hrvSDNN])
        // Once 25 December is before the period, there is nothing to miss.
        #expect(SavedAudit(read("2025-12-26 00:00", nil), readAt: Self.end, after: c).noLongerReadable.isEmpty)
    }

    @Test func aSharedReportSaysHowOldItIs() throws {
        var kept = Self.everything
        func shared() -> AuditReport { var r = report(kept); r.readStatus = kept.readStatus; return r }
        #expect(shared().readNotice(.english) == "Read from Health on 2026-06-01 00:00.")
        #expect(!shared().markdown(.english).contains("not new results"))
        kept.noteFailedAttempt(.noData, at: at("2026-06-02 09:30"))
        #expect(shared().markdown(.english).contains(
            "**Last report, not new results.** Read from Health on 2026-06-01 00:00. The read on 2026-06-02 09:30 found no readable data."))
        #expect(shared().markdown(.chinese).contains("**上一次的报告，不是新结果。** 数据读取时间：2026-06-01 00:00。2026-06-02 09:30 的读取没有找到可读数据。"))
        #expect(String(decoding: try shared().jsonData(), as: UTF8.self).contains("failedAttempt"))
        #expect(report(kept).readNotice(.english) == nil)
    }

    @Test func recoveryClearsEveryWarning() throws {
        var partial = SavedAudit(Self.full.removing(Self.lost), readAt: Self.end, after: Self.everything)
        partial.noteFailedAttempt(.error, at: Self.end)
        let recovered = SavedAudit(Self.full, readAt: Self.end.addingTimeInterval(60), after: partial)
        #expect(recovered.failedAttempt == nil && recovered.noLongerReadable.isEmpty)
        #expect(try report(recovered).jsonData() == report(Self.everything).jsonData())
    }

    @Test func aShorterPeriodIsNotALoss() {
        var year = Self.full
        year.windowStart = at("2025-06-01 00:00")
        year.quantities.append(q(.dietaryCaffeine, 80, at("2025-09-01 09:00")))
        let long = SavedAudit(year, readAt: Self.end)
        #expect(SavedAudit(Self.full, readAt: Self.end, after: long).noLongerReadable.isEmpty)
    }

    @Test func missingInputsLowerOnlyTheFeaturesThatNeedThem() {
        func after(_ metrics: Set<MetricType>) -> SavedAudit {
            SavedAudit(Self.full.removing(metrics), readAt: Self.end, after: Self.everything)
        }
        for f in Feature.allCases where f != .continuousStress { #expect(row(f, Self.everything).verdict == .go, "\(f)") }

        let noHeartRate = after([.heartRate])
        #expect(row(.overnightRecovery, noHeartRate).verdict == .partial)
        #expect(row(.longTermTrend, noHeartRate).verdict == .go)
        #expect(row(.overnightMultiSignal, noHeartRate).verdict == .defer)
        #expect(row(.intradayLoad, noHeartRate).verdict == .defer)
        #expect(!report(noHeartRate).recommendation.enabledFeatures.contains(.intradayLoad))

        // Coverage alone would still pass, and even look better, without any workouts to leave out.
        let noWorkouts = row(.intradayLoad, after([.workouts]))
        #expect(noWorkouts.measured! >= row(.intradayLoad, Self.everything).measured!)
        #expect(noWorkouts.verdict == .partial && noWorkouts.missingInputs == [.workouts])

        for f in [Feature.overnightRecovery, .longTermTrend, .overnightMultiSignal, .intradayLoad] {
            #expect(row(f, after([.hrvSDNN])).verdict == .defer)
            #expect(row(f, after([.sleepAnalysis])).verdict == .defer)
        }
        // Never having logged a workout is not a fault.
        #expect(row(.intradayLoad, SavedAudit(Self.full.removing([.workouts]), readAt: Self.end)).verdict == .go)
    }

    @Test func opensAFileSavedByTheFirstVersion() throws {
        let old = try JSONEncoder().encode(Self.full)
        let opened = try SavedAudit.decode(old, fileDate: Self.end)
        #expect(opened.readAt == Self.end && opened.failedAttempt == nil && opened.noLongerReadable.isEmpty)
        #expect(try report(opened).jsonData() == report(Self.everything).jsonData())
        #expect(throws: (any Error).self) { try SavedAudit.decode(Data("{}".utf8), fileDate: Self.end) }
    }
}
