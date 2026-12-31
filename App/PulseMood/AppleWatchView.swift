import PulseMoodCore
import SwiftUI

/// Whether the Apple Watch gets the last result. Off until it is turned on here.
struct AppleWatchView: View {
    @Environment(AuditModel.self) private var model

    var body: some View {
        let watch = model.watch
        List {
            Section {
                Toggle("Show on Apple Watch", isOn: Binding { watch.sender.isOn } set: { $0 ? watch.turnOn() : watch.turnOff() })
                    .disabled(model.isDeletionPending)
                switch watch.reach {
                case .unknown: EmptyView()
                case .noWatch: Label("No Apple Watch is paired with this iPhone.", systemImage: "applewatch.slash")
                case .noApp: Label("PulseMood isn't on your Apple Watch yet. You can add it in the Watch app on this iPhone.", systemImage: "arrow.down.app")
                case .ready:
                    if !watch.sender.isOn, watch.sender.settings.mustClear {
                        Label("The last result is still to be taken off the Watch. PulseMood keeps trying.", systemImage: "clock")
                    }
                }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your Apple Watch gets the last result in words, which signals say so, and when Health was read. It gets no measured value, and none of your notes.")
                    Text("The result leaves the Watch at noon of the next day, and when you turn this off or delete it here. If the Watch is out of reach, it goes once they are connected again, and at noon in any case.")
                    Text("The Watch changes only after PulseMood was opened on this iPhone.")
                    if model.isSampleData { Text("Sample data is never sent.") }
                }
            }
        }
        .navigationTitle("Apple Watch")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { watch.start() }
    }
}
