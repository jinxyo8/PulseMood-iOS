import PulseMoodCore
import SwiftUI

/// Makes a row open its explanation when tapped.
struct Explainable<Content: View>: View {
    @Environment(AuditModel.self) private var model
    let topic: ExplanationTopic
    @ViewBuilder let content: Content

    var body: some View {
        Button { model.explaining = topic } label: {
            content.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Explains what this means")
    }
}

/// A section title with an info button beside it.
struct ExplainedHeader: View {
    @Environment(AuditModel.self) private var model
    let title: LocalizedStringKey
    let topic: ExplanationTopic

    init(_ title: LocalizedStringKey, _ topic: ExplanationTopic) {
        self.title = title
        self.topic = topic
    }

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Button { model.explaining = topic } label: {
                Image(systemName: "info.circle").font(.body).frame(minWidth: 44, minHeight: 32).contentShape(.rect)
            }
            .foregroundStyle(.tint)
            .accessibilityLabel(Text("Explain \(Text(title))"))
        }
    }
}

/// First row of every results list, so the feature gets found.
struct ExplanationHint: View {
    var body: some View {
        Explainable(topic: .readingResults) {
            Label("Tap any row to see what it means.", systemImage: "info.circle")
        }
    }
}

struct ExplanationView: View {
    @Environment(\.dismiss) private var dismiss
    let topic: ExplanationTopic
    let report: AuditReport
    let isSampleData: Bool

    init(topic: ExplanationTopic, report: AuditReport, isSampleData: Bool) {
        self.topic = topic
        self.report = report
        self.isSampleData = isSampleData
    }

    var body: some View {
        let e = Explanation(topic, report: report, language: .app)
        NavigationStack {
            List {
                Section { Text(e.what) }
                Section(isSampleData ? "In this made-up data" : "Your data") {
                    Text(e.yours)
                }
                if !e.terms.isEmpty {
                    Section("What each part means") {
                        ForEach(e.terms, id: \.self) { term in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(term.name).font(.subheadline.weight(.semibold))
                                Text(term.meaning).foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                if !e.tips.isEmpty {
                    Section("General tips") {
                        ForEach(e.tips, id: \.self) { Text($0) }
                    }
                }
                Section("Keep in mind") { Text(e.limit) }
            }
            .navigationTitle(e.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
