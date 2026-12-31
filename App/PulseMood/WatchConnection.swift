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
    let sender = WatchSender(UserDefaults.standard.decoded("watch") ?? .init(), channel: ActiveWatch()) { UserDefaults.standard.encode($0, "watch") }
    /// The user's own result.
    @ObservationIgnored var current: () -> RecoverySnapshot? = { nil }

    /// Without anything to send or take away, there is no connection at all.
    func startIfNeeded() {
        guard sender.isNeeded(now: .now) else { return }
        guard WCSession.isSupported() else { reach = .noWatch; return }
        guard WCSession.default.delegate == nil else { return refresh() }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func turnOn(sending result: RecoverySnapshot?) {
        sender.turnOn(sending: result, now: .now)
        startIfNeeded()
    }

    func turnOff(_ cleared: RecoverySnapshot) {
        sender.turnOff(cleared, now: .now)
        startIfNeeded()
    }

    /// Once connected, and when a Watch or the app on it comes or goes.
    private func refresh() {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        reach = !session.isPaired ? .noWatch : !session.isWatchAppInstalled ? .noApp : .ready
        sender.reconcile(current: current(), now: .now)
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

/// iOS gives every Watch a folder of its own, and deletes it with the app on that Watch.
@MainActor
private final class ActiveWatch: WatchChannel {
    private var session: WCSession { WCSession.default }
    private var file: PrivateFile? {
        session.watchDirectoryURL.map { PrivateFile(folder: $0.appending(path: "PulseMood", directoryHint: .isDirectory), name: "state.json", isAlwaysReadable: true) }
    }

    var isReady: Bool { session.activationState == .activated && session.isPaired && session.isWatchAppInstalled && session.watchDirectoryURL != nil }

    func loadState() throws -> WatchSender.WatchState? {
        guard let file else { throw CocoaError(.fileReadUnknown) }
        return try file.load().map { try JSONDecoder().decode(WatchSender.WatchState.self, from: $0) }
    }

    func save(_ state: WatchSender.WatchState) throws {
        guard let file else { throw CocoaError(.fileWriteUnknown) }
        try file.save(JSONEncoder().encode(state))
    }

    func deliver(_ message: Data) throws { try session.updateApplicationContext([WatchMessage.key: message]) }
}
