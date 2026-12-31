import SwiftUI

/// Whether the watch face shows the result too. Off until it is turned on here, because others can see a watch face.
struct WatchFaceView: View {
    @Environment(PhoneConnection.self) private var phone
    @AppStorage(PhoneConnection.showsOnFace) private var isOn = false

    var body: some View {
        List {
            Section {
                Toggle("Show on watch face", isOn: $isOn)
            } footer: {
                Text("The watch face then shows the last result in a few words. Others can see it.")
            }
            Section {
                Text("To add it, hold your finger on the watch face, tap Edit and choose PulseMood.")
            }
        }
        .navigationTitle("Watch face")
        .onChange(of: isOn) { phone.updateFace() }
    }
}
