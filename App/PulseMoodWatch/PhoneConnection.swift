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
        return WatchKeeper(file: TodayStore())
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

    /// The file can't be read while the Watch is locked, so it is tried again when the app is looked at.
    func resume() {
        keeper.open(now: .now)
        keeper.expire(now: .now)
    }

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
        let data = session.receivedApplicationContext[RecoverySnapshot.messageKey] as? Data, failed = state != .activated
        Task { @MainActor in
            hasFailed = failed
            take(data)
        }
    }
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        let data = context[RecoverySnapshot.messageKey] as? Data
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
        let keeper = WatchKeeper(file: NoFile()), now = Date.now
        if let state = OvernightRecovery.State(rawValue: name) {
            let made = RecoverySnapshot.madeUp(state, isDated: UserDefaults.standard.bool(forKey: "dated"), now: now, zone: .current)
            if let data = try? made.encoded() { keeper.take(data, now: now) }
        } else if name == "none", let data = try? RecoverySnapshot(.nothingNew(nil), record: 0, number: 1, healthReadAt: now, now: now).encoded() {
            keeper.take(data, now: now)
        } else if name == "newer" {
            keeper.take(Data(#"{"schema":999}"#.utf8), now: now)
        }
        return keeper
    }()
}
#endif
