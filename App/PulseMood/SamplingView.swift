import Charts
import PulseMoodCore
import SwiftUI

struct SamplingView: View {
    var body: some View {
        ReportScreen(title: "Sampling") { r in
            Section {
                ValueRow(label: "Samples on a typical day", value: Show.number(r.cadence.samplesPerDay?.p50), topic: .sampleCounts)
                ValueRow(label: "Samples on a typical night", value: Show.number(r.nights.hrvPerNightMedian), topic: .sampleCounts)
                ValueRow(label: "Days without any",
                         value: Show.percent(r.availability.first { $0.metric == .hrvSDNN }?.missingDayRate), topic: .hrv)
            } header: {
                ExplainedHeader("Heart rate variability", .hrv)
            }
            QuantileSection(title: "Time between samples, awake", values: r.cadence.intervalMinutesAwake,
                            longest: r.cadence.longestAwakeGapMinutes, topic: .gapsAwake)
            QuantileSection(title: "Time between samples, asleep", values: r.cadence.intervalMinutesAsleep,
                            longest: r.cadence.longestAsleepGapMinutes, topic: .gapsAsleep)
            Section {
                Chart(r.hourly, id: \.hour) { item in
                    BarMark(x: .value("Hour", item.hour), y: .value("Chance", (item.probability ?? 0) * 100))
                        .accessibilityLabel("\(item.hour):00")
                        .accessibilityValue(Show.percent(item.probability))
                }
                .chartXScale(domain: -0.5...23.5)
                .chartXAxis { AxisMarks(values: [0, 6, 12, 18]) { AxisGridLine(); AxisValueLabel() } }
                .chartYAxis { AxisMarks(format: Decimal.FormatStyle.Percent.percent.scale(1)) }
                .frame(height: 180)
                .padding(.vertical, 8)
            } header: {
                ExplainedHeader("Chance of a sample, by hour of day", .hourlyChance)
            }
            Section {
                ForEach(r.distributions, id: \.context) { d in
                    ValueRow(verbatim: d.context.title(.app),
                             value: Show.samples(String(localized: "\(Show.number(d.medianMs)) ms"), d.sampleCount), topic: .hrvBySituation)
                }
            } header: {
                ExplainedHeader("HRV by situation", .hrvBySituation)
            }
        }
    }
}

private struct QuantileSection: View {
    let title: LocalizedStringKey
    let values: Cadence.Quantiles?
    let longest: Double?
    let topic: ExplanationTopic

    var body: some View {
        Section {
            ValueRow(label: "Half are within", value: Show.minutes(values?.p50), topic: topic)
            ValueRow(label: "75% are within", value: Show.minutes(values?.p75), topic: topic)
            ValueRow(label: "90% are within", value: Show.minutes(values?.p90), topic: topic)
            ValueRow(label: "95% are within", value: Show.minutes(values?.p95), topic: topic)
            ValueRow(label: "Longest gap", value: Show.minutes(longest), topic: topic)
        } header: {
            ExplainedHeader(title, topic)
        }
    }
}
