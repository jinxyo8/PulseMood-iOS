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
    private(set) var faceRequests: [FaceRequest] = []
    private(set) var refused = 0
    private var waiting: [WKWatchConnectivityRefreshBackgroundTask] = []
    private var watchers: [NSKeyValueObservation] = []
    private var hasFailed = false

    func start() {
        snapshot = Shared.snapshot
        let session = WCSession.default
        session.delegate = self
        // What was delivered has been queued for the main actor before these change, so `finish` always comes after it.
        watchers = [session.observe(\.activationState) { [weak self] _, _ in Task { @MainActor in self?.finish() } },
                    session.observe(\.hasContentPending) { [weak self] _, _ in Task { @MainActor in self?.finish() } }]
        session.activate()
    }

    /// When the app is looked at. The iPhone also gets to know when the watch face asked.
    func refresh() {
        faceRequests = Shared.faceRequests
        guard WCSession.default.activationState == .activated, let data = try? JSONEncoder().encode(faceRequests) else { return }
        WCSession.default.transferUserInfo(["face": data])
    }

    /// watchOS gives the app time in the background until everything has arrived.
    func keep(_ task: WKWatchConnectivityRefreshBackgroundTask) {
        waiting.append(task)
        finish()
    }

    private func finish() {
        guard hasFailed || (WCSession.default.activationState == .activated && !WCSession.default.hasContentPending) else { return }
        for task in waiting { task.setTaskCompletedWithSnapshot(false) }
        waiting = []
    }

    private func activated(_ failed: Bool) {
        hasFailed = failed
        finish()
    }

    /// `isAgain`: what had arrived earlier is looked at once more at every start.
    private func take(_ data: Data?, at arrived: Date, isAgain: Bool = false) {
        defer { finish() }
        guard let data, let new = try? JSONDecoder().decode(Snapshot.self, from: data), new.number != snapshot?.number else { return }
        // An older one never replaces a newer one or a deletion.
        let isOld = new.number < (snapshot?.number ?? 0)
        if isOld {
            refused += 1
        } else {
            (snapshot, arrivedAt) = (new, arrived)
            Shared.snapshot = new
            WidgetCenter.shared.reloadAllTimelines()
        }
        if isOld, isAgain { return }
        let answer = Answer(number: new.number, way: new.way, isDeletion: new.word == nil, sentAt: new.sentAt, arrivedAt: arrived,
                            wasOpen: WKApplication.shared().applicationState == .active, wasRefused: isOld)
        if let content = try? JSONEncoder().encode(answer) { WCSession.default.transferUserInfo(["answer": content]) }
    }
}

extension WatchLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        let data = session.receivedApplicationContext["snapshot"] as? Data, now = Date.now, failed = state != .activated
        Task { @MainActor in
            take(data, at: now, isAgain: true)
            activated(failed)
        }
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
