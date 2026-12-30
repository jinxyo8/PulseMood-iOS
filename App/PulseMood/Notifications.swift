import Foundation
import Observation
import PulseMoodCore
import UserNotifications

/// The notifications of the iPhone. PulseMood has no others than these reminders.
struct SystemReminders: ReminderCenter {
    func permission() async -> ReminderKeeper.Permission { await Self.status() }
    func ask() async -> Bool { await Self.request() }
    func add(_ request: ReminderPlan.Request) async throws { try await Self.plan(request) }
    func removeAll() async { await Self.clear() }
    func remaining() async -> Int { await Self.count() }

    private nonisolated static func status() async -> ReminderKeeper.Permission {
        await withCheckedContinuation { answer in
            UNUserNotificationCenter.current().getNotificationSettings { @Sendable settings in
                switch settings.authorizationStatus {
                case .notDetermined: answer.resume(returning: .notAsked)
                case .denied: answer.resume(returning: .denied)
                default: answer.resume(returning: .allowed)
                }
            }
        }
    }

    /// Only to be seen: no sound and no number on the icon.
    private nonisolated static func request() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])) ?? false
    }

    private nonisolated static func plan(_ request: ReminderPlan.Request) async throws {
        let content = UNMutableNotificationContent()
        // Others may see it, so it says nothing about the user.
        content.title = String(localized: "A minute to breathe?")
        content.threadIdentifier = "breathe"
        try await UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: request.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: request.time, repeats: false)))
    }

    private nonisolated static func clear() async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    private nonisolated static func count() async -> Int {
        let center = UNUserNotificationCenter.current()
        let waiting = await withCheckedContinuation { answer in
            center.getPendingNotificationRequests { @Sendable requests in answer.resume(returning: requests.count) }
        }
        return await withCheckedContinuation { answer in
            center.getDeliveredNotifications { @Sendable shown in answer.resume(returning: waiting + shown.count) }
        }
    }
}

/// A tap on a reminder opens the exercise. It never starts by itself.
@MainActor @Observable
final class ReminderTaps: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ReminderTaps()
    var wantsToBreathe = false

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        Task { @MainActor in wantsToBreathe = true }
        done()
    }
}

#if DEBUG && targetEnvironment(simulator)
/// `-fakeNotifications allow` or `deny`, so that the button tests don't depend on the question of the system.
final class FakeReminders: ReminderCenter {
    private let isAllowed: Bool
    init?() {
        guard let answer = UserDefaults.standard.string(forKey: "fakeNotifications") else { return nil }
        isAllowed = answer == "allow"
    }
    func permission() async -> ReminderKeeper.Permission { isAllowed ? .allowed : .denied }
    func ask() async -> Bool { isAllowed }
    func add(_ request: ReminderPlan.Request) async throws {}
    func removeAll() async {}
    func remaining() async -> Int { 0 }
}
#endif
