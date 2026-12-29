import PulseMoodCore
import SwiftUI

struct FeasibilityView: View {
    @Environment(AuditModel.self) private var model

    var body: some View {
        @Bindable var model = model
        ReportScreen(title: "Feasibility") { r in
            Section {
                ForEach(r.feasibility, id: \.feature) { row in
                    Explainable(topic: .init(row.feature)) { FeasibilityRowView(row: row) }
                        // Without this the divider starts at the verdict's icon.
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                }
            } header: {
                ExplainedHeader("What your data can support", .readingResults)
            }
            Section {
                ValueRow(label: "Fresh up to", value: Show.minutes(r.recommendation.highFreshMinutes), topic: .proposedSettings)
                ValueRow(label: "Fairly fresh up to", value: Show.minutes(r.recommendation.mediumFreshMinutes), topic: .proposedSettings)
                ValueRow(label: "Out of date after", value: Show.minutes(r.recommendation.staleMinutes), topic: .proposedSettings)
                ValueRow(label: "Left out after a workout", value: Show.minutes(r.recommendation.workoutExclusionMinutes), topic: .proposedSettings)
                ValueRow(label: "Compare days by", value: r.recommendation.primaryCoordinate.title(.app), topic: .proposedSettings)
            } header: {
                ExplainedHeader("Proposed settings for the next phase", .proposedSettings)
            } footer: {
                Text("These are proposals. Nothing is locked until you decide.")
            }
            if !r.recommendation.sparseContexts.isEmpty {
                Section {
                    ForEach(r.recommendation.sparseContexts, id: \.self) { context in
                        Explainable(topic: .sparseSituations) { Text(context.title(.app)) }
                    }
                } header: {
                    ExplainedHeader("Too few samples to judge within 60 days", .sparseSituations)
                }
            }
            Section {
                ShareLink("Report in English", item: MarkdownReport(name: "PulseMood audit", text: r.markdown(.english)),
                          preview: SharePreview("PulseMood audit"))
                ShareLink("Report in Chinese", item: MarkdownReport(name: "PulseMood 数据审计", text: r.markdown(.chinese)),
                          preview: SharePreview("PulseMood 数据审计"))
                ShareLink("Data as JSON", item: JSONReport(report: r), preview: SharePreview("PulseMood audit.json"))
            } header: {
                ExplainedHeader("Share", .sharedReports)
            } footer: {
                Text("Reports include dates, device names and average HRV, but no individual readings. The calibration summary below shares less. Nothing leaves this iPhone until you share it.")
            }
            .disabled(model.isSharingPaused)
            Section {
                Button("Preview calibration summary") { model.previewingCalibration = true }
            } footer: {
                Text("A smaller summary for setting up the next version. It has no health readings, dates or device names.")
            }
            .disabled(model.isSharingPaused)
        }
        .sheet(isPresented: $model.previewingCalibration) {
            if let calibration = model.calibration { CalibrationView(calibration: calibration) }
        }
    }
}

private struct FeasibilityRowView: View {
    let row: FeasibilityRow

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(row.feature.title(.app))
                Spacer()
                Label(row.verdict.title(.app), systemImage: symbol).foregroundStyle(color)
            }
            Text(detail).font(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        guard row.missingInputs.isEmpty, let measured = row.measured, let threshold = row.threshold else { return row.advice(.app) }
        let show: (Double) -> String = { row.feature == .longTermTrend ? String(localized: "\(Show.number($0)) days") : Show.percent($0) }
        return String(localized: "\(show(measured)) measured, \(show(threshold)) needed. \(row.advice(.app))")
    }

    private var symbol: String {
        switch row.verdict {
        case .go: "checkmark.circle.fill"
        case .partial: "circle.lefthalf.filled"
        case .defer: "pause.circle"
        case .notViable: "xmark.circle"
        }
    }

    private var color: Color {
        switch row.verdict {
        case .go: .green
        case .partial: .orange
        case .defer, .notViable: .secondary
        }
    }
}
