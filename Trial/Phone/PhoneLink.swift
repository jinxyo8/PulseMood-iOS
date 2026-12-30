import Foundation
import Observation
import WatchConnectivity

/// Sends made-up results to the Watch and collects its answers.
@MainActor @Observable
final class PhoneLink: NSObject {
    private(set) var isPaired = false
    private(set) var isInstalled = false
    private(set) var isReachable = false
    private(set) var isOnFace = false
    private(set) var faceSendsLeft = 0
    private(set) var lastSent: Snapshot?
    private(set) var problem: String?
    /// Newest first.
    private(set) var answers: [Answer] = []

    func start() {
        guard WCSession.isSupported() else { problem = "WatchConnectivity isn't supported"; return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func refresh() {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        (isPaired, isInstalled, isReachable) = (session.isPaired, session.isWatchAppInstalled, session.isReachable)
        (isOnFace, faceSendsLeft) = (session.isComplicationEnabled, session.remainingComplicationUserInfoTransfers)
    }

    func send(_ way: Snapshot.Way) {
        let number = nextNumber()
        send(Snapshot(number: number, word: Snapshot.words[number % 3], way: way, sentAt: .now, expiresAt: .now.addingTimeInterval(600)))
    }

    func sendDeletion() { send(Snapshot(number: nextNumber(), word: nil, way: .context, sentAt: .now, expiresAt: .now)) }

    private func send(_ snapshot: Snapshot) {
        do {
            let content = ["snapshot": try JSONEncoder().encode(snapshot)]
            if snapshot.way == .face { WCSession.default.transferCurrentComplicationUserInfo(content) } else { try WCSession.default.updateApplicationContext(content) }
            (lastSent, problem) = (snapshot, nil)
        } catch {
            problem = "\(error)"
        }
        refresh()
    }

    /// Goes on after a restart, so that the Watch never takes a new one for an old one.
    private func nextNumber() -> Int {
        let number = UserDefaults.standard.integer(forKey: "number") + 1
        UserDefaults.standard.set(number, forKey: "number")
        return number
    }

    private func add(_ data: Data) {
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data), !answers.contains(answer) else { return }
        answers.insert(answer, at: 0)
    }
}

extension PhoneLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        Task { @MainActor in refresh() }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) { Task { @MainActor in refresh() } }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) { Task { @MainActor in refresh() } }
    nonisolated func session(_ session: WCSession, didReceiveUserInfo info: [String: Any] = [:]) {
        guard let data = info["answer"] as? Data else { return }
        Task { @MainActor in add(data) }
    }
}
