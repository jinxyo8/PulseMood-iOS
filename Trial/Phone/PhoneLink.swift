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
    private(set) var answers: [Answer] = (PhoneLink.kept("answers") ?? []) { didSet { Self.keep(answers, "answers") } }
    /// When the watch face first asked for each number, and when somebody saw it there.
    private(set) var asked: [Int: Date] = (PhoneLink.kept("asked") ?? [:]) { didSet { Self.keep(asked, "asked") } }
    private(set) var seen: [Int: Date] = (PhoneLink.kept("seen") ?? [:]) { didSet { Self.keep(seen, "seen") } }

    /// Kept over a restart, so that nothing of a trial is lost.
    private static func kept<T: Decodable>(_ key: String) -> T? { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
    private static func keep<T: Encodable>(_ value: T, _ key: String) { UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key) }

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

    /// A result from before the last one, as if it had been delayed. The Watch must turn it down.
    func sendOld() {
        guard let last = lastSent, last.number > 1 else { return }
        send(Snapshot(number: last.number - 1, word: "more", way: .context, sentAt: .now, expiresAt: .now.addingTimeInterval(600)), isOld: true)
    }

    /// Tapped at the moment the last result appears on the watch face.
    func markSeen() {
        if let number = lastSent?.number, seen[number] == nil { seen[number] = .now }
    }

    func sendDeletion() { send(Snapshot(number: nextNumber(), word: nil, way: .context, sentAt: .now, expiresAt: .now)) }

    private func send(_ snapshot: Snapshot, isOld: Bool = false) {
        guard WCSession.default.activationState == .activated else { problem = "not connected"; return }
        do {
            let content = ["snapshot": try JSONEncoder().encode(snapshot)]
            if snapshot.way == .face { WCSession.default.transferCurrentComplicationUserInfo(content) } else { try WCSession.default.updateApplicationContext(content) }
            if !isOld { lastSent = snapshot }
            problem = nil
        } catch {
            problem = "error \((error as NSError).code)"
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
        let answer = info["answer"] as? Data, face = info["face"] as? Data
        Task { @MainActor in
            if let answer { add(answer) }
            if let face, let requests = try? JSONDecoder().decode([FaceRequest].self, from: face) {
                for r in requests { if let number = r.number { asked[number] = min(asked[number] ?? r.at, r.at) } }
            }
        }
    }
}
