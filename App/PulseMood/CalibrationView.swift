import CoreTransferable
import PulseMoodCore
import SwiftUI
import UniformTypeIdentifiers

/// Shows every line of the calibration summary before anything can be shared.
struct CalibrationView: View {
    @Environment(AuditModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let calibration: Calibration
    /// Off each time the preview opens, so an earlier choice never carries over.
    @State private var includesVariation = false

    var body: some View {
        let summary = calibration.shared(includingVariation: includesVariation)
        NavigationStack {
            List {
                Section {
                    Text("This shows how often your data is recorded, so the next version can be set up for you. It has no health readings, dates or device names.")
                    if model.isSampleData {
                        SampleNote()
                    } else if model.saved?.failedAttempt != nil {
                        warning("This is from your last report, not a new read.")
                    }
                    if model.report?.noLongerReadable.isEmpty == false {
                        warning("The last read was missing some data, so these numbers may be too low.")
                    }
                }
                Section {
                    Toggle("Include night-to-night HRV variation", isOn: $includesVariation)
                        .disabled(!calibration.hasVariation)
                } footer: {
                    if calibration.hasVariation {
                        Text("Two numbers calculated from your HRV. They show how much it varies, not how high it is. They help spot slow changes, but they are health information, so this is your choice.")
                    } else {
                        Text("There isn't enough data, or not enough variation in it. This needs at least 30 nights with HRV, and 20 pairs of nights in a row.")
                    }
                }
                ForEach(summary.sections(.app), id: \.title) { section in
                    Section(section.title) {
                        ForEach(section.rows, id: \.label) { row in
                            LabeledContent { Text(row.value).monospacedDigit() } label: { Text(row.label) }
                        }
                    }
                }
                Section {
                    ShareLink("Share as text", item: SummaryFile.Text(summary: summary, language: .app),
                              preview: SharePreview("PulseMood calibration"))
                    ShareLink("Share as JSON", item: SummaryFile.JSON(summary: summary),
                              preview: SharePreview("PulseMood calibration.json"))
                } header: {
                    Text("Share")
                } footer: {
                    if model.isSampleData {
                        Text("Sample data can't be shared, because it could be mistaken for yours.")
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(verbatim: CalibrationSummary.privacyNote(.app))
                            Text("Both files contain only what's shown here. Nothing leaves this iPhone until you share it.")
                        }
                    }
                }
                .disabled(model.isSampleData)
            }
            .navigationTitle("Calibration summary")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func warning(_ text: LocalizedStringKey) -> some View {
        Label { Text(text) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
    }
}

private enum SummaryFile {
    struct Text: Transferable {
        let summary: CalibrationSummary
        let language: ReportLanguage
        static var transferRepresentation: some TransferRepresentation {
            DataRepresentation(exportedContentType: .plainText) { Data($0.summary.markdown($0.language).utf8) }
                .suggestedFileName { _ in "PulseMood calibration.md" }
        }
    }

    struct JSON: Transferable {
        let summary: CalibrationSummary
        static var transferRepresentation: some TransferRepresentation {
            DataRepresentation(exportedContentType: .json) { try $0.summary.jsonData() }
                .suggestedFileName { _ in "PulseMood calibration.json" }
        }
    }
}
