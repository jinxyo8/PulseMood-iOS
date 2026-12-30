import HealthKit
import Observation
import UIKit

/// Finds out whether Health wakes the app for new sleep, and whether that new sleep can be read then. Nothing of it is kept.
@MainActor @Observable
final class SleepWatcher {
    private(set) var state = t("Off", "关闭")
    private(set) var isOn = false
    /// Newest first, kept for the next morning. Times and fixed words only.
    private(set) var log = UserDefaults.standard.stringArray(forKey: "log") ?? []
    private let store = HKHealthStore()
    private let type = HKCategoryType(.sleepAnalysis)
    private var query: HKObserverQuery?
    /// Goes up with every stop. A read that was still running then writes nothing more.
    private var session = 0

    /// After every start of the app, also one by Health itself.
    func resume() {
        if UserDefaults.standard.bool(forKey: "watching") { Task { await start(asking: false) } }
    }

    func start(asking: Bool = true) async {
        guard query == nil else { return }
        // At once, because Health expects the query as soon as it has opened the app.
        if !asking { watch() }
        do {
            if asking {
                try await store.requestAuthorization(toShare: [], read: [type])
                // From here on, only what is added later counts as new.
                _ = try await readNew()
                watch()
            }
            try await store.enableBackgroundDelivery(for: type, frequency: .immediate)
            (state, isOn) = (t("Allowed", "允许"), true)
            UserDefaults.standard.set(true, forKey: "watching")
        } catch {
            await stop()
            state = t("Refused, error \((error as NSError).code)", "被拒绝，错误 \((error as NSError).code)")
        }
    }

    func stop() async {
        session += 1
        if let query { store.stop(query) }
        query = nil
        try? await store.disableBackgroundDelivery(for: type)
        UserDefaults.standard.removeObject(forKey: "watching")
        UserDefaults.standard.removeObject(forKey: "place")
        (state, isOn) = (t("Off", "关闭"), false)
    }

    private func watch() {
        let mine = session
        let new = HKObserverQuery(sampleType: type, predicate: nil) { @Sendable [weak self] _, done, error in
            let called = Date.now, code = error.map { ($0 as NSError).code }
            // Health wants to hear back once this is dealt with. It isn't marked as safe to pass on, but it is only called once.
            nonisolated(unsafe) let done = done
            Task { @MainActor in
                await self?.woken(at: called, problem: code, session: mine)
                done()
            }
        }
        query = new
        store.execute(new)
    }

    private func woken(at called: Date, problem: Int?, session mine: Int) async {
        guard mine == session else { return }
        let isOpen = UIApplication.shared.applicationState != .background, isUnlocked = UIApplication.shared.isProtectedDataAvailable
        var result = problem.map { "error \($0)" } ?? ""
        if problem == nil {
            do { result = try await readNew() ? "new sleep read" : "nothing new" } catch { result = "couldn't read, error \((error as NSError).code)" }
        }
        guard mine == session else { return }
        log.insert("woken \(called.formatted(date: .numeric, time: .standard)): app \(isOpen ? "open" : "in the background"), protected data \(isUnlocked ? "available" : "not available"), \(result), took \(String(format: "%.1f", Date.now.timeIntervalSince(called))) s", at: 0)
        log = Array(log.prefix(50))
        UserDefaults.standard.set(log, forKey: "log")
    }

    /// Whether there is anything added since the last time. Only the place in the list is kept, which says nothing about sleep.
    private func readNew() async throws -> Bool {
        let mine = session
        let place = UserDefaults.standard.data(forKey: "place").flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: $0) }
        let found = try await HKAnchoredObjectQueryDescriptor(predicates: [.categorySample(type: type)], anchor: place).result(for: store)
        guard mine == session else { return false }
        UserDefaults.standard.set(try NSKeyedArchiver.archivedData(withRootObject: found.newAnchor, requiringSecureCoding: true), forKey: "place")
        return !found.addedSamples.isEmpty
    }
}
