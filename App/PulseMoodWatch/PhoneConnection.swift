import Foundation
import Observation
import PulseMoodCore
import WatchConnectivity
import WatchKit

/// Takes what the iPhone sends. The Watch asks for nothing, reads nothing from Health and sends nothing back.
@MainActor @Observable
final class PhoneConnection: NSObject {
    let keeper: WatchKeeper = {
        #if DEBUG && targetEnvironment(simulator)
        if let made = MadeUp.keeper { return made }
        #endif
        return WatchKeeper(file: TodayStore(), place: TodayStore(placeOfLastMessage: ()))
    }()
    @ObservationIgnored private var tasks: [WKWatchConnectivityRefreshBackgroundTask] = []
    @ObservationIgnored private var watchers: [NSKeyValueObservation] = []
    @ObservationIgnored private var hasFailed = false

    func start() {
        #if DEBUG && targetEnvironment(simulator)
        if MadeUp.keeper != nil { return }
        #endif
        keeper.open(now: .now)
        let session = WCSession.default
        session.delegate = self
        // What was delivered has been queued for the main actor before these change, so `finish` always comes after it.
        watchers = [session.observe(\.activationState) { [weak self] _, _ in Task { @MainActor in self?.finish() } },
                    session.observe(\.hasContentPending) { [weak self] _, _ in Task { @MainActor in self?.finish() } }]
        session.activate()
    }

    /// The result can't be read while the Watch is locked, and a deadline may have passed. So both are looked at again with the app.
    func resume() { keeper.open(now: .now) }

    /// watchOS gives the app time in the background until everything has arrived.
    func keep(_ task: WKWatchConnectivityRefreshBackgroundTask) {
        tasks.append(task)
        finish()
    }

    private func finish() {
        guard hasFailed || (WCSession.default.activationState == .activated && !WCSession.default.hasContentPending) else { return }
        for task in tasks { task.setTaskCompletedWithSnapshot(true) }
        tasks = []
    }

    private func take(_ data: Data?) {
        if let data { keeper.take(data, now: .now) }
        finish()
    }
}

extension PhoneConnection: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        let data = session.receivedApplicationContext[WatchMessage.key] as? Data, failed = state != .activated
        Task { @MainActor in
            hasFailed = failed
            // Without a connection there is no newer message either.
            keeper.reconcile(with: data, now: .now)
            finish()
        }
    }
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        let data = context[WatchMessage.key] as? Data
        Task { @MainActor in take(data) }
    }
}

#if DEBUG && targetEnvironment(simulator)
/// `-madeUp less`, `-madeUp none` or `-madeUp newer`, and `-dated YES`: for the pictures. Never on disk.
@MainActor private enum MadeUp {
    final class NoFile: TodayFile {
        func load() throws -> Data? { nil }
        func save(_ data: Data) throws {}
        func delete() throws {}
    }

    static let keeper: WatchKeeper? = {
        guard let name = UserDefaults.standard.string(forKey: "madeUp") else { return nil }
        let keeper = WatchKeeper(file: NoFile(), place: NoFile()), now = Date.now
        if let state = OvernightRecovery.State(rawValue: name) {
            let made = RecoverySnapshot.madeUp(state, isDated: UserDefaults.standard.bool(forKey: "dated"), now: now, zone: .current)
            keeper.reconcile(with: try? JSONEncoder().encode(WatchMessage(made)), now: now)
        } else if name == "none" {
            let none = RecoverySnapshot(.nothingNew(nil), record: 0, number: 1, healthReadAt: now, now: now)
            keeper.reconcile(with: try? JSONEncoder().encode(WatchMessage(none)), now: now)
        } else if name == "newer" {
            keeper.reconcile(with: Data("later".utf8), now: now)
        }
        return keeper
    }()
}
#endif
