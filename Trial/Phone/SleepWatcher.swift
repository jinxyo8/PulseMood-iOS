import HealthKit
import Observation
import UIKit

/// Finds out whether Health wakes the app for new sleep, and whether it can be read then. Nothing of the sleep is kept.
@MainActor @Observable
final class SleepWatcher {
    private(set) var state = t("Off", "关闭")
    /// Newest first, kept for the next morning.
    private(set) var log = UserDefaults.standard.stringArray(forKey: "log") ?? []
    private let store = HKHealthStore()
    private let type = HKCategoryType(.sleepAnalysis)
    private var isWatching = false

    /// After every start of the app, also one by Health itself.
    func resume() {
        if UserDefaults.standard.bool(forKey: "watching") { Task { await start(asking: false) } }
    }

    func start(asking: Bool = true) async {
        guard !isWatching else { return }
        do {
            if asking { try await store.requestAuthorization(toShare: [], read: [type]) }
            isWatching = true
            watch()
            try await store.enableBackgroundDelivery(for: type, frequency: .immediate)
            state = t("Allowed", "允许")
            UserDefaults.standard.set(true, forKey: "watching")
        } catch {
            isWatching = false
            state = t("Refused: ", "被拒绝：") + error.localizedDescription
        }
    }

    private func watch() {
        store.execute(HKObserverQuery(sampleType: type, predicate: nil) { @Sendable [weak self] _, done, error in
            let problem = error?.localizedDescription
            // Health wants to hear back once this is dealt with. The closure isn't marked as safe to pass on, but it is only called once.
            nonisolated(unsafe) let done = done
            Task { @MainActor in
                await self?.woken(problem)
                done()
            }
        })
    }

    private func woken(_ problem: String?) async {
        let isOpen = UIApplication.shared.applicationState != .background, isUnlocked = UIApplication.shared.isProtectedDataAvailable
        var result = problem.map { "error: \($0)" } ?? ""
        if problem == nil {
            do {
                let found = try await HKSampleQueryDescriptor(predicates: [.categorySample(type: type)], sortDescriptors: [], limit: 1).result(for: store)
                result = found.isEmpty ? "read, nothing there" : "read"
            } catch {
                result = "couldn't read: \((error as NSError).code)"
            }
        }
        log.insert("\(Date.now.formatted(date: .numeric, time: .standard)): app \(isOpen ? "open" : "in the background"), iPhone \(isUnlocked ? "unlocked" : "locked"), \(result)", at: 0)
        log = Array(log.prefix(50))
        UserDefaults.standard.set(log, forKey: "log")
    }
}
