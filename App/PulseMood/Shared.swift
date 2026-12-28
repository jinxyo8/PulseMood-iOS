import CoreTransferable
import PulseMoodCore
import SwiftUI
import UniformTypeIdentifiers

/// Shows the report's content, or what to do when there isn't one yet.
struct ReportScreen<Content: View>: View {
    @Environment(AuditModel.self) private var model
    let title: LocalizedStringKey
    @ViewBuilder let content: (AuditReport) -> Content

    var body: some View {
        NavigationStack {
            Group {
                if let report = model.report {
                    List {
                        ReportStatusSection(report: report)
                        content(report)
                    }
                } else {
                    ContentUnavailableView("No audit yet", systemImage: "heart.text.square",
                                           description: Text("Read your Health data from the Overview tab first."))
                }
            }
            .navigationTitle(title)
        }
    }
}

/// Keeps made-up results from being mistaken for real ones.
struct SampleNote: View {
    var body: some View { Label("This is made-up sample data, not yours.", systemImage: "testtube.2") }
}

struct ValueRow: View {
    private let label: Text
    private let value: String
    private let topic: ExplanationTopic

    init(label: LocalizedStringKey, value: String, topic: ExplanationTopic) {
        (self.label, self.value, self.topic) = (Text(label), value, topic)
    }

    /// For labels that already come in the app's language.
    init(verbatim label: String, value: String, topic: ExplanationTopic) {
        (self.label, self.value, self.topic) = (Text(verbatim: label), value, topic)
    }

    var body: some View {
        Explainable(topic: topic) { LabeledContent { Text(value).monospacedDigit() } label: { label } }
    }
}

enum Show {
    static func percent(_ x: Double?) -> String { x.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "–" }
    static func number(_ x: Double?, _ digits: Int = 0) -> String {
        x.map { $0.formatted(.number.precision(.fractionLength(digits))) } ?? "–"
    }
    static func minutes(_ x: Double?) -> String { x.map { String(localized: "\(number($0)) min") } ?? "–" }
    static func samples(_ start: String, _ count: Int) -> String {
        count == 0 ? String(localized: "No samples") : String(localized: "\(start), \(count) samples")
    }
}

extension ReportLanguage {
    /// The language iOS picked for the app: Settings > Apps > PulseMood > Language.
    static var app: ReportLanguage {
        Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true ? .chinese : .english
    }
}

struct MarkdownReport: Transferable {
    let name: String
    let text: String
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .plainText) { Data($0.text.utf8) }
            .suggestedFileName { $0.name + ".md" }
    }
}

struct JSONReport: Transferable {
    let report: AuditReport
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { try $0.report.jsonData() }
            .suggestedFileName { _ in "PulseMood audit.json" }
    }
}
