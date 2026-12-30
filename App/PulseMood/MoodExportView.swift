import PulseMoodCore
import SwiftUI
import UniformTypeIdentifiers

/// Shows exactly what the file would hold, and saves it only where the user says. Apart from every other report.
struct MoodExportView: View {
    @Environment(AuditModel.self) private var model
    /// Off every time the page opens, also after another tab.
    @State private var ownWords = false
    @State private var file: MoodFileDocument?
    @State private var result: Outcome?

    private enum Outcome { case saved, failed }

    var body: some View {
        let words = MoodTexts.app, export = MoodExport(model.moods.book.notes, ownWords: ownWords, .app)
        List {
            Section {
                Text("A table of all your notes, for you to keep or to open in a spreadsheet. It holds nothing that was measured.")
                Toggle("Include what you wrote yourself", isOn: $ownWords)
            } footer: {
                Text("Your texts and the names of your own labels. Without them, the table only says that a note had an own label.")
            }
            Section {
                Button("Save as a file") { file = MoodFileDocument(data: export.csv) }.disabled(export.rows.isEmpty || model.moods.state != .open)
                switch result {
                case .saved: Label("Saved. PulseMood keeps no copy of the file, and “Delete saved data” doesn't reach it.", systemImage: "checkmark")
                case .failed: Label("The file wasn't saved.", systemImage: "exclamationmark.triangle")
                case nil: EmptyView()
                }
            } footer: {
                Text("You choose the place. Whoever can open the file there can read it. It isn't encrypted.")
            }
            Section {
                ForEach(Array(export.rows.enumerated()), id: \.offset) { _, row in
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(zip(export.header, row).enumerated()), id: \.offset) { _, field in
                            if !field.1.isEmpty { LabeledContent { Text(verbatim: field.1) } label: { Text(verbatim: field.0) }.font(.footnote) }
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                export.rows.count == 1 ? Text("Preview: 1 note") : Text("Preview: \(export.rows.count) notes")
            }
        }
        .navigationTitle("Export notes")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: ownWords) { result = nil }
        // Coming back is a new export, so the user's own words need a new yes.
        .onDisappear { (ownWords, file, result) = (false, nil, nil) }
        // The system writes the file straight to the chosen place. PulseMood makes none of its own that could be left behind.
        .fileExporter(isPresented: Binding(get: { file != nil }, set: { if !$0 { file = nil } }), document: file, contentType: .commaSeparatedText,
                      defaultFilename: words.fileName) { outcome in
            result = if case .success = outcome { .saved } else { .failed }
        }
        .coveredWhenAway()
    }
}

struct MoodFileDocument: FileDocument {
    static let readableContentTypes = [UTType.commaSeparatedText]
    let data: Data

    init(data: Data) { self.data = data }
    /// PulseMood never opens one.
    init(configuration: ReadConfiguration) throws { throw CocoaError(.featureUnsupported) }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
