import Charts
import PulseMoodCore
import SwiftUI

struct CoverageView: View {
    private struct Point: Identifiable {
        let id: String
        let kind: String
        let minutes: Int
        let share: Double
    }

    var body: some View {
        ReportScreen(title: "Coverage") { r in
            Section {
                Chart(points(r.coverage)) { p in
                    LineMark(x: .value("Minutes", p.minutes), y: .value("Covered", p.share * 100))
                        .foregroundStyle(by: .value("Kind", p.kind))
                    PointMark(x: .value("Minutes", p.minutes), y: .value("Covered", p.share * 100))
                        .foregroundStyle(by: .value("Kind", p.kind))
                }
                // A little past 180, so its label fits.
                .chartXScale(domain: 0...195)
                .chartYScale(domain: 0...100)
                .chartXAxis { AxisMarks(values: r.coverage.rows.map(\.minutes)) { AxisGridLine(); AxisValueLabel(anchor: .top) } }
                .chartYAxis { AxisMarks(format: Decimal.FormatStyle.Percent.percent.scale(1)) }
                .frame(height: 200)
                .padding(.vertical, 8)
                ForEach(r.coverage.rows, id: \.minutes) {
                    ValueRow(label: "Within \($0.minutes) min",
                             value: String(localized: "\(Show.percent($0.raw)) all, \(Show.percent($0.effective)) usable"), topic: .wakingCoverage)
                }
            } header: {
                ExplainedHeader("Waking time with a recent HRV sample", .wakingCoverage)
            } footer: {
                Text("From \(r.coverage.reliableDays) days with clear sleep times. \(r.coverage.unreliableDays) other days are left out. Usable samples exclude workouts, mindful sessions and suspect readings.")
            }
            Section {
                ForEach(r.coverage.removedByFilter, id: \.flag) {
                    ValueRow(verbatim: title($0.flag), value: "\($0.count)", topic: .leftOut)
                }
            } header: {
                ExplainedHeader("Daytime samples left out", .leftOut)
            }
            Section {
                ForEach(r.workoutImpact.curve, id: \.fromMinute) { p in
                    ValueRow(label: "\(p.fromMinute)–\(p.toMinute) min",
                             value: Show.samples(Show.percent(p.relativeChange), p.sampleCount), topic: .afterWorkout)
                }
            } header: {
                ExplainedHeader("HRV after a workout, compared with rest", .afterWorkout)
            }
            Section {
                ForEach(r.maturity, id: \.context) { m in
                    ValueRow(verbatim: m.context.title(.app), value: String(localized: "\(m.tier.label), \(m.validDays) days"), topic: .maturity)
                }
            } header: {
                ExplainedHeader("Baseline maturity", .maturity)
            } footer: {
                Text("L0 shows raw readings only. L4 allows every kind of analysis.")
            }
        }
    }

    private func points(_ c: CoverageSummary) -> [Point] {
        c.rows.flatMap { row in
            [(String(localized: "All"), row.raw), (String(localized: "Usable"), row.effective)].compactMap { kind, share in
                share.map { Point(id: "\(kind)\(row.minutes)", kind: kind, minutes: row.minutes, share: $0) }
            }
        }
    }

    private func title(_ flag: QualityFlag) -> String {
        switch flag {
        case .postWorkoutWindow: String(localized: "Soon after a workout")
        case .activeBreathing: String(localized: "Paced breathing")
        case .potentialConfounder: String(localized: "During a mindful session")
        case .artifactSuspect: String(localized: "Suspect reading")
        }
    }
}
