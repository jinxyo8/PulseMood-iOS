#if DEBUG && targetEnvironment(simulator)
import PulseMoodCore
import SwiftUI
import WidgetKit

/// The places of a watch face with made-up results, because a simulated watch face can't be set up by a script. `-page facesSmall` or `facesWide`.
struct FacePictures: View {
    let isWide: Bool
    private let now = Date.now

    var body: some View {
        VStack(spacing: 4) {
            if isWide {
                wide(shown(.less))
                wide(shown(.oneSignal))
                wide(shown(.more, isDated: true))
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(spacing: 4), count: 3), spacing: 4) {
                    ForEach(OvernightRecovery.State.allCases, id: \.self) { small(shown($0)) }
                    small(nil)
                    small(shown(.more, hasCharacter: false))
                    // Too small for a date.
                    small(shown(.more, isDated: true))
                }
            }
            Text(verbatim: keychain).font(.system(size: 9))
        }
    }

    private func small(_ shown: FaceContent.Shown?) -> some View { FaceView(shown: shown, family: .accessoryCircular).frame(width: 42, height: 42).clipShape(.circle) }
    private func wide(_ shown: FaceContent.Shown?) -> some View { FaceView(shown: shown, family: .accessoryRectangular).frame(width: 150, height: 47) }

    private func shown(_ state: OvernightRecovery.State, isDated: Bool = false, hasCharacter: Bool = true) -> FaceContent.Shown? {
        FaceContent.madeUp(state, isDated: isDated, hasCharacter: hasCharacter, now: now)
    }

    /// Whether this build may use the keychain it shares with the watch face.
    private var keychain: String {
        let store = FaceStore(), text = Data("test".utf8)
        do {
            try store.save(text)
            let isSame = try store.load() == text
            try store.delete()
            return try "Keychain: \(isSame && store.load() == nil ? "works" : "wrong")"
        } catch { return "Keychain: \(error)" }
    }
}
#endif
