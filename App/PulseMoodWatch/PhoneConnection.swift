import Foundation
import Observation
import PulseMoodCore
import WatchConnectivity
import WatchKit
import WidgetKit

/// Takes what the iPhone sends. The Watch asks for nothing, reads nothing from Health and sends nothing back.
@MainActor @Observable
final class PhoneConnection: NSObject {
    let keeper: WatchKeeper = {
        #if DEBUG && targetEnvironment(simulator)
        if let made = MadeUp.keeper { return made }
        #endif
        return WatchKeeper(file: TodayStore(), place: TodayStore(placeOfLastMessage: ()))
    }()
    static let showsOnFace = "showsOnWatchFace"
    @ObservationIgnored private let face = FacePublisher(file: FaceStore(), mark: TodayStore(markOfWatchFace: ())) { WidgetCenter.shared.reloadAllTimelines() }
    @ObservationIgnored private var tasks: [WKWatchConnectivityRefreshBackgroundTask] = []
    @ObservationIgnored private var watchers: [NSKeyValueObservation] = []
    @ObservationIgnored private var hasFailed = false

    func start() {
        #if DEBUG && targetEnvironment(simulator)
        if MadeUp.keeper != nil { return }
        #endif
        keeper.open(now: .now)
        updateFace()
        let session = WCSession.default
        session.delegate = self
        // What was delivered has been queued for the main actor before these change, so `finish` always comes after it.
        watchers = [session.observe(\.activationState) { [weak self] _, _ in Task { @MainActor in self?.finish() } },
                    session.observe(\.hasContentPending) { [weak self] _, _ in Task { @MainActor in self?.finish() } }]
        session.activate()
        // Without the app on the iPhone there may never be an answer.
        Task {
            try? await Task.sleep(for: .seconds(5))
            keeper.stopWaiting(now: .now)
            updateFace()
        }
    }

    /// The result can't be read while the Watch is locked, and a deadline may have passed. So both are looked at again with the app.
    func resume() {
        #if DEBUG && targetEnvironment(simulator)
        if MadeUp.keeper != nil { return }
        #endif
        keeper.open(now: .now)
        let session = WCSession.default
        if hasFailed {
            session.activate()
        } else if session.activationState == .activated {
            keeper.reconcile(Self.check(session.receivedApplicationContext), now: .now)
        }
        updateFace()
    }

    /// Every minute while the app is open.
    func expire() {
        keeper.expire(now: .now)
        updateFace()
    }

    /// After everything that may have changed what the app shows. Before a task in the background ends, so that watchOS still hears of it.
    func updateFace() {
        #if DEBUG && targetEnvironment(simulator)
        if MadeUp.keeper != nil { return }
        #endif
        let settings = UserDefaults.standard
        face.update(keeper.page(at: .now, in: .current), isOn: settings.bool(forKey: Self.showsOnFace), hasCharacter: settings.object(forKey: "showsCharacter") as? Bool ?? true)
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

    /// The newest message, which watchOS keeps also over a restart.
    private nonisolated static func check(_ context: [String: Any]) -> WatchKeeper.Check { (context[WatchMessage.key] as? Data).map { .message($0) } ?? .noMessage }
}

extension PhoneConnection: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        let failed = state != .activated, found = failed ? WatchKeeper.Check.failed : Self.check(session.receivedApplicationContext)
        Task { @MainActor in
            hasFailed = failed
            keeper.reconcile(found, now: .now)
            updateFace()
            finish()
        }
    }
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        let data = context[WatchMessage.key] as? Data, newest = Self.check(session.receivedApplicationContext)
        Task { @MainActor in
            if let data { keeper.take(data, now: .now) }
            // In case the order was lost, which only this can set anew.
            keeper.reconcile(newest, now: .now)
            updateFace()
            finish()
        }
    }
}

#if DEBUG && targetEnvironment(simulator)
/// `-madeUp less`, `none`, `nothing`, `failed` or `newer`, and `-dated YES`: for the pictures. Never on disk.
@MainActor private enum MadeUp {
    final class NoFile: TodayFile {
        func load() throws -> Data? { nil }
        func save(_ data: Data) throws {}
        func delete() throws {}
    }

    private static func message(_ made: RecoverySnapshot) -> WatchKeeper.Check { (try? JSONEncoder().encode(WatchMessage(made))).map { .message($0) } ?? .failed }

    static let keeper: WatchKeeper? = {
        guard let name = UserDefaults.standard.string(forKey: "madeUp") else { return nil }
        let keeper = WatchKeeper(file: NoFile(), place: NoFile()), now = Date.now
        if let state = OvernightRecovery.State(rawValue: name) {
            let made = RecoverySnapshot.madeUp(state, isDated: UserDefaults.standard.bool(forKey: "dated"), now: now, zone: .current)
            keeper.reconcile(message(made), now: now)
        } else if name == "none" {
            let none = RecoverySnapshot(.nothingNew(nil), record: 0, number: 1, healthReadAt: now, now: now)
            keeper.reconcile(message(none), now: now)
        } else if name == "nothing" {
            keeper.reconcile(.noMessage, now: now)
        } else if name == "failed" {
            keeper.reconcile(.failed, now: now)
        } else if name == "newer" {
            keeper.reconcile(.message(Data("later".utf8)), now: now)
        }
        return keeper
    }()
}
#endif
