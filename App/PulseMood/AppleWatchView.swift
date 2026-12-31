import PulseMoodCore
import SwiftUI

/// Whether the Apple Watch gets the last result. Off until it is turned on here.
struct AppleWatchView: View {
    @Environment(AuditModel.self) private var model

    var body: some View {
        let watch = model.watch
        List {
            Section {
                Toggle("Show on Apple Watch", isOn: Binding { watch.sender.isOn } set: { model.showOnWatch($0) })
                    .disabled(model.isDeletionPending)
                switch watch.reach {
                case .unknown: EmptyView()
                case .noWatch: Label("No Apple Watch is paired with this iPhone.", systemImage: "applewatch.slash")
                case .noApp: Label("PulseMood isn't on your Apple Watch yet. You can add it in the Watch app on this iPhone.", systemImage: "arrow.down.app")
                case .ready: EmptyView()
                }
                if watch.sender.isClearing { Label("The last result is still to be taken off the Watch. PulseMood keeps trying.", systemImage: "clock") }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your Apple Watch gets the last result in words, which signals say so, and when Health was read. It gets no measured value, and none of your notes.")
                    Text("The Watch stops showing a result at noon of the next day. When you turn this off or delete it here, PulseMood asks the Watch to remove it at once. That can take time while they aren't connected, and PulseMood can't tell when it is done.")
                    Text("The watch face has a switch of its own, in PulseMood on the Watch. It is off at first.")
                    Text("The Watch changes only after PulseMood was opened on this iPhone.")
                    if model.isSampleData { Text("Sample data is never sent.") }
                }
            }
        }
        .navigationTitle("Apple Watch")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { watch.startIfNeeded() }
    }
}
