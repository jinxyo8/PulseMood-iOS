import PulseMoodCore
import SwiftUI

/// Turns the character on or off and changes one line on Today, nothing else. Rules: docs/algorithms/character-and-tone.md.
struct ToneView: View {
    @AppStorage("tone") private var tone = Tone.plain
    @AppStorage("showsCharacter") private var showsCharacter = true

    var body: some View {
        List {
            Section {
                Toggle("Show character", isOn: $showsCharacter)
            } footer: {
                Text("A small character on Today that repeats the result. It says nothing the words don't say, and moves only when the result is new.")
            }
            Section {
                Picker("Tone", selection: $tone) {
                    ForEach(Tone.allCases, id: \.self) { tone in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: tone.name(.app))
                            Text(verbatim: tone.line(.app)).font(.subheadline).foregroundStyle(Color.explanation)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text("Tone")
            } footer: {
                Text("This line is the same whatever the result is. The tone never changes the result, its reasons or how old it is.")
            }
        }
        .navigationTitle("Character and tone")
        .navigationBarTitleDisplayMode(.inline)
    }
}
