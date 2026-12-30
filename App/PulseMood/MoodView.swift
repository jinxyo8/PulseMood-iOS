import PulseMoodCore
import SwiftUI

extension MoodTexts {
    static var app: MoodTexts { MoodTexts(.app) }
}

/// Notes about how the user feels, apart from everything that is measured. Rules: docs/algorithms/mood-notes.md.
struct MoodView: View {
    @Environment(AuditModel.self) private var model

    var body: some View {
        // Deleting everything starts all pages again: open ones, what is typed there and the switch of the export.
        MoodPages().id(model.moods.generation)
    }
}

private struct MoodPages: View {
    @Environment(AuditModel.self) private var model
    @State private var editing: MoodDraft?
    @State private var failure: MoodFailure?
    @State private var path = MoodPages.startPath

    private enum Page: Hashable { case week, labels, export }

    /// For the screenshot step: `-week YES`.
    private static var startPath: [Page] {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "week") { return [.week] }
        #endif
        return []
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                switch model.moods.state {
                case .open: notes
                case .closed:
                    if model.isDeletionPending {
                        Label("The saved data is being deleted.", systemImage: "trash")
                    } else {
                        ProgressView()
                    }
                case .unreadable:
                    Section {
                        Label("Your notes can't be read right now. Nothing is written until they can.", systemImage: "exclamationmark.triangle")
                        Button("Try again") { model.moods.open() }
                    }
                    deleteAll
                case .newer:
                    Section { Label("These notes were made with a newer version of PulseMood. Update the app to read them.", systemImage: "exclamationmark.triangle") }
                    deleteAll
                }
            }
            .navigationTitle("Mood")
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .week: WeekView()
                case .labels: LabelsView()
                case .export: MoodExportView()
                }
            }
            .sheet(item: $editing) { MoodEditor(draft: $0) }
            .failureAlert($failure)
        }
        .coveredWhenAway()
    }

    @ViewBuilder private var notes: some View {
        let book = model.moods.book
        Section {
            ForEach(MoodWord.allCases, id: \.self) { word in
                Button { editing = MoodDraft(word) } label: {
                    Label { Text(verbatim: MoodTexts.app.name(word)).foregroundStyle(Color.primary) } icon: { Image(systemName: word.symbol) }
                }
                .accessibilityIdentifier("mood-\(word.rawValue)")
            }
        } header: {
            Text("How do you feel?")
        } footer: {
            Text("Five words, none better than another. Write as often as you like, or not at all. Notes stay on this iPhone and never change a result.")
        }
        Section {
            NavigationLink("Weekly look back", value: Page.week)
            NavigationLink("Labels", value: Page.labels)
            if !book.notes.isEmpty { NavigationLink("Export notes", value: Page.export) }
        }
        ForEach(days(book), id: \.day) { group in
            Section {
                ForEach(group.notes) { note in
                    Button { editing = MoodDraft(note) } label: { NoteRow(note: note) }
                        .foregroundStyle(Color.primary)
                }
                .onDelete { offsets in
                    let ids = offsets.map { group.notes[$0].id }
                    do { for id in ids { try model.moods.remove(id) } } catch { failure = .delete }
                }
            } header: {
                Text(verbatim: TrendTexts.app.date(group.day))
            }
        }
        if model.moods.hasSomething { deleteAll }
    }

    private var deleteAll: some View { DeleteNotesSection(failure: $failure) }

    private func days(_ book: MoodBook) -> [(day: LocalDay, notes: [MoodNote])] {
        Dictionary(grouping: book.notes, by: \.day).sorted { $0.key > $1.key }.map { ($0.key, $0.value) }
    }
}

enum MoodFailure: Identifiable {
    case save, delete
    var id: Self { self }
}

private extension View {
    func failureAlert(_ failure: Binding<MoodFailure?>) -> some View {
        alert("That didn't work", isPresented: Binding(get: { failure.wrappedValue != nil }, set: { if !$0 { failure.wrappedValue = nil } }), presenting: failure.wrappedValue) { _ in
            Button("OK", role: .cancel) {}
        } message: { failure in
            switch failure {
            case .save: Text("The note couldn't be saved. Nothing has changed.")
            case .delete: Text("This couldn't be deleted. It is still there.")
            }
        }
    }
}

private struct DeleteNotesSection: View {
    @Environment(AuditModel.self) private var model
    @Binding var failure: MoodFailure?
    @State private var confirms = false

    var body: some View {
        Section {
            Button("Delete all notes", role: .destructive) { confirms = true }
                .alert("Delete all mood notes?", isPresented: $confirms) {
                    Button("Cancel", role: .cancel) {}
                    Button("Delete all notes", role: .destructive) { do { try model.moods.deleteAll() } catch { failure = .delete } }
                } message: {
                    Text("This removes every note and your own labels. PulseMood has no copy. Nothing else is deleted.")
                }
        }
    }
}

private struct NoteRow: View {
    let note: MoodNote

    var body: some View {
        let words = MoodTexts.app
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: words.name(note.word))
                Text(verbatim: time).font(.subheadline).foregroundStyle(Color.explanation)
                if !note.labels.isEmpty {
                    Text(verbatim: note.labels.map(words.name).formatted(.list(type: .and, width: .narrow))).font(.subheadline).foregroundStyle(Color.explanation)
                }
                if !note.text.isEmpty { Text(verbatim: note.text).font(.subheadline).lineLimit(3) }
                if note.isAddedLater { Text("Added later").font(.footnote).foregroundStyle(Color.explanation) }
            }
            .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: note.word.symbol)
        }
        .accessibilityElement(children: .combine)
    }

    /// By the clock of the place where the note was made, with the place if it isn't here.
    private var time: String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = note.zone
        let time = note.time.formatted(style), here = TimeZone.current
        guard note.zone.secondsFromGMT(for: note.time) != here.secondsFromGMT(for: note.time) else { return time }
        return time + " · " + (note.zone.localizedName(for: .shortGeneric, locale: .current) ?? note.timeZoneId)
    }
}

extension MoodWord {
    /// Only to tell them apart. No faces and no colours, which would say which one is better.
    var symbol: String {
        switch self {
        case .calm: "leaf"
        case .focused: "scope"
        case .anxious: "waveform.path"
        case .drained: "battery.25percent"
        case .wired: "bolt"
        }
    }
}

/// A note while it is being written. It is nowhere on disk before "Save".
struct MoodDraft: Identifiable {
    let id: UUID
    let old: MoodNote?
    var word: MoodWord
    var labels: [MoodLabel]
    var text: String
    var time: Date
    let zone: TimeZone

    init(_ word: MoodWord) {
        (id, old, self.word, labels, text, time, zone) = (UUID(), nil, word, [], "", .now, .current)
    }

    init(_ note: MoodNote) {
        (id, old, word, labels, text, time, zone) = (note.id, note, note.word, note.labels, note.text, note.time, note.zone)
    }

    func made(now: Date) -> MoodNote {
        guard var note = old else { return MoodNote(id: id, word, labels: labels, text: text, at: time, in: zone, now: now) }
        note.word = word
        note.set(labels: labels)
        note.set(text: text)
        if time != note.time { note.set(time: time, now: now) }
        return note
    }
}

private struct MoodEditor: View {
    @Environment(AuditModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: MoodDraft
    @State private var failure: MoodFailure?
    @State private var wasDeleted = false

    init(draft: MoodDraft) { _draft = State(initialValue: draft) }

    var body: some View {
        let words = MoodTexts.app
        NavigationStack {
            Form {
                Section {
                    Picker("Mood", selection: $draft.word) {
                        ForEach(MoodWord.allCases, id: \.self) { Text(verbatim: words.name($0)).tag($0) }
                    }
                    DatePicker("When", selection: $draft.time, in: ...Date.now)
                        .environment(\.timeZone, draft.zone)
                }
                Section("Labels, if you like") {
                    ForEach(choices, id: \.self) { label in
                        Toggle(isOn: chosen(label)) { Text(verbatim: words.name(label)) }
                    }
                }
                Section {
                    TextField("Text, if you like", text: $draft.text, axis: .vertical).lineLimit(3...8)
                } footer: {
                    let left = MoodNote.charactersLeft(draft.text)
                    if left < 0 {
                        Label("\(-left) characters too many. Shorten the text to save it.", systemImage: "exclamationmark.triangle")
                    } else if left <= 100 {
                        Text("\(left) characters left.")
                    } else {
                        Text("Up to \(MoodNote.longestText) characters.")
                    }
                }
                if let old = draft.old {
                    Section {
                        Button("Delete this note", role: .destructive) {
                            do { try model.moods.remove(old.id); dismiss() } catch { failure = .delete }
                        }
                    }
                }
            }
            .navigationTitle(draft.old == nil ? "New note" : "Change note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(MoodNote.charactersLeft(draft.text) < 0) }
            }
            .failureAlert($failure)
            .alert("This note was deleted", isPresented: $wasDeleted) { Button("OK") { dismiss() } }
        }
        .interactiveDismissDisabled()
        .coveredWhenAway()
        // Everything is being deleted: what is written here goes too.
        .onChange(of: model.moods.state) { _, state in if state == .closed { dismiss() } }
    }

    /// Those to choose from, and those that this note has although they aren't offered any more.
    private var choices: [MoodLabel] {
        let offered = model.moods.book.labels
        return offered + (draft.old?.labels ?? []).filter { !offered.contains($0) }
    }

    private func chosen(_ label: MoodLabel) -> Binding<Bool> {
        Binding { draft.labels.contains(label) } set: { on in
            draft.labels.removeAll { $0 == label }
            if on { draft.labels.append(label) }
        }
    }

    private func save() {
        do {
            let note = draft.made(now: .now)
            if draft.old == nil { try model.moods.add(note) } else { try model.moods.change(note) }
            dismiss()
        } catch MoodKeeper.Problem.deletedMeanwhile {
            wasDeleted = true
        } catch { failure = .save }
    }
}

private struct LabelsView: View {
    @Environment(AuditModel.self) private var model
    @State private var new = ""
    @State private var failure: MoodFailure?

    var body: some View {
        let labels = model.moods.book.labels, missing = MoodLabel.offered.filter { !labels.contains($0) }
        List {
            Section {
                ForEach(labels, id: \.self) { Text(verbatim: MoodTexts.app.name($0)) }
                    .onDelete { offsets in set(labels.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)) }
                    .onMove { from, to in
                        var moved = labels
                        moved.move(fromOffsets: from, toOffset: to)
                        set(moved)
                    }
                HStack {
                    TextField("Your own label", text: $new).onSubmit(add)
                    Button("Add", action: add).disabled(MoodLabel(own: new) == nil)
                }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if new.count > MoodLabel.longest, MoodLabel(own: new) == nil {
                        Label("A label can have up to \(MoodLabel.longest) characters.", systemImage: "exclamationmark.triangle")
                    }
                    Text("Swipe to take one away. Older notes keep it.")
                }
            }
            if !missing.isEmpty {
                Section { Button("Bring back PulseMood's labels") { set(labels + missing) } }
            }
        }
        .navigationTitle("Labels")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
        .failureAlert($failure)
        .coveredWhenAway()
    }

    private func add() {
        guard let label = MoodLabel(own: new) else { return }
        if set(model.moods.book.labels + [label]) { new = "" }
    }

    @discardableResult private func set(_ labels: [MoodLabel]) -> Bool {
        do { try model.moods.setLabels(labels); return true } catch { failure = .save; return false }
    }
}

/// Covers what is personal while the app isn't in use, so that the app switcher doesn't show it.
private struct CoveredWhenAway: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content.overlay {
            if scenePhase != .active {
                ZStack {
                    Rectangle().fill(.background)
                    Image(systemName: "lock").font(.largeTitle).foregroundStyle(.secondary)
                }
                .ignoresSafeArea()
                .accessibilityHidden(true)
            }
        }
    }
}

extension View {
    func coveredWhenAway() -> some View { modifier(CoveredWhenAway()) }
}
