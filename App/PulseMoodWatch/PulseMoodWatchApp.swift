import SwiftUI
import WatchKit

@main
struct PulseMoodWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: Delegate

    var body: some Scene {
        WindowGroup {
            #if DEBUG && targetEnvironment(simulator)
            switch UserDefaults.standard.string(forKey: "page") {
            case "facesSmall": FacePictures(isWide: false)
            case "facesWide": FacePictures(isWide: true)
            default: ResultView().environment(delegate.phone)
            }
            #else
            ResultView().environment(delegate.phone)
            #endif
        }
    }

    /// Starts here, because a delivery may open the app in the background without any screen.
    final class Delegate: NSObject, WKApplicationDelegate {
        let phone = PhoneConnection()

        func applicationDidFinishLaunching() { phone.start() }

        func handle(_ tasks: Set<WKRefreshBackgroundTask>) {
            for task in tasks {
                if let task = task as? WKWatchConnectivityRefreshBackgroundTask { phone.keep(task) } else { task.setTaskCompletedWithSnapshot(false) }
            }
        }
    }
}
