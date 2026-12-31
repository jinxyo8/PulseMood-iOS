import Foundation
import Observation
import PulseMoodCore
import WatchConnectivity

/// Hands the last result to the Apple Watch, and every deletion of one. Rules: docs/algorithms/apple-watch.md.
/// iOS keeps only the newest and delivers it when it reaches the Watch, also while neither app is open.
@MainActor @Observable
final class WatchConnection: NSObject {
    enum Reach { case unknown, noWatch, noApp, ready }

    private(set) var reach = Reach.unknown
    let sender = WatchSender(UserDefaults.standard.decoded("watch") ?? .init(), keep: { UserDefaults.standard.encode($0, "watch") }) { data in
        let session = WCSession.default
        guard session.activationState == .activated else { throw WCError(.sessionNotActivated) }
        try session.updateApplicationContext([RecoverySnapshot.messageKey: data])
    }
    /// The user's own result, and a deletion newer than everything before it.
    @ObservationIgnored var current: () -> RecoverySnapshot? = { nil }
    @ObservationIgnored var cleared: () -> RecoverySnapshot? = { nil }

    /// Without anything to send or take away, there is no connection at all.
    func startIfNeeded() { if sender.settings != .init() { start() } }

    func start() {
        guard WCSession.isSupported() else { reach = .noWatch; return }
        guard WCSession.default.delegate == nil else { return refresh() }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func turnOn() {
        sender.turnOn(sending: current())
        start()
    }

    func turnOff() {
        guard sender.settings != .init(), let cleared = cleared() else { return }
        sender.turnOff(cleared)
        start()
    }

    /// Once connected, and when a Watch or the app on it comes or goes. A new Watch has nothing yet, so it is sent again.
    private func refresh() {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        reach = !session.isPaired ? .noWatch : !session.isWatchAppInstalled ? .noApp : .ready
        if sender.isOn, let current = current() { sender.offer(current) }
        sender.send { cleared() }
    }
}

extension WatchConnection: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        Task { @MainActor in refresh() }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    /// Another Watch was chosen.
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) { Task { @MainActor in refresh() } }
}
