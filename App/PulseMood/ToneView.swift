import PulseMoodCore
import SwiftUI

/// Changes one line on Today and nothing else. Rules: docs/algorithms/character-and-tone.md.
struct ToneView: View {
    @AppStorage("tone") private var tone = Tone.plain

    var body: some View {
        List {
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
            } footer: {
                Text("This line is the same whatever the result is. The tone never changes the result, its reasons or how old it is.")
            }
        }
        .navigationTitle("Tone")
        .navigationBarTitleDisplayMode(.inline)
    }
}
