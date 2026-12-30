import Foundation
import Observation
import WatchConnectivity
import WatchKit
import WidgetKit

/// Takes what the iPhone sends, hands it to the watch face, and answers with the time it arrived.
@MainActor @Observable
final class WatchLink: NSObject {
    private(set) var snapshot: Snapshot?
    private(set) var arrivedAt: Date?
    private(set) var faceAskedAt: Date?
    private var waiting: [WKWatchConnectivityRefreshBackgroundTask] = []

    func start() {
        // Without sharing, this one lasts until the app closes.
        snapshot = Shared.snapshot
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func refresh() { faceAskedAt = Shared.faceAskedAt }

    /// watchOS gives the app time in the background until everything has arrived.
    func keep(_ task: WKWatchConnectivityRefreshBackgroundTask) {
        waiting.append(task)
        finish()
    }

    private func finish() {
        guard WCSession.default.activationState == .activated, !WCSession.default.hasContentPending else { return }
        for task in waiting { task.setTaskCompletedWithSnapshot(false) }
        waiting = []
    }

    private func take(_ data: Data?, at arrived: Date) {
        defer { finish() }
        // An older one never replaces a newer one.
        guard let data, let new = try? JSONDecoder().decode(Snapshot.self, from: data), new.number > (snapshot?.number ?? 0) else { return }
        (snapshot, arrivedAt) = (new, arrived)
        Shared.snapshot = new
        WidgetCenter.shared.reloadAllTimelines()
        let answer = Answer(number: new.number, way: new.way, isDeletion: new.word == nil, sentAt: new.sentAt, arrivedAt: arrived,
                            wasOpen: WKApplication.shared().applicationState == .active)
        if let content = try? JSONEncoder().encode(answer) { WCSession.default.transferUserInfo(["answer": content]) }
    }
}

extension WatchLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        let data = session.receivedApplicationContext["snapshot"] as? Data, now = Date.now
        Task { @MainActor in take(data, at: now) }
    }
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        let data = context["snapshot"] as? Data, now = Date.now
        Task { @MainActor in take(data, at: now) }
    }
    nonisolated func session(_ session: WCSession, didReceiveUserInfo info: [String: Any] = [:]) {
        let data = info["snapshot"] as? Data, now = Date.now
        Task { @MainActor in take(data, at: now) }
    }
}
