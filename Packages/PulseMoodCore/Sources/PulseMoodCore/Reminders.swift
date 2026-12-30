import Foundation
import Observation

/// When the user wants to be asked for a minute of breathing. It has nothing to do with Health or with any result.
public struct ReminderPlan: Codable, Hashable, Sendable {
    public var isOn = false
    public var hour = 15
    public var minute = 0
    /// As in `Calendar`: 1 is Sunday.
    public var weekdays: Set<Int> = Set(1...7)
    /// No reminder on this day any more.
    public var pausedDay: LocalDay?

    /// Planned one by one and renewed whenever the app opens. If it is never opened, the reminders end by themselves.
    public static let daysAhead = 28

    public init() {}

    public struct Request: Hashable, Sendable {
        public var id: String
        /// Without a time zone: the time on the clock, wherever the user is.
        public var time: DateComponents
    }

    /// One for each day, and never one that is already past.
    public func requests(after now: Date, in zone: TimeZone) -> [Request] {
        guard isOn else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let today = LocalDay(now, in: zone)
        return (0..<Self.daysAhead).compactMap { ahead in
            let day = today.advanced(by: ahead)
            guard day != pausedDay else { return nil }
            // Midday, because midnight doesn't exist on every day.
            let noon = DayEnd.midnight(after: day, in: zone).addingTimeInterval(-12 * 3600)
            var time = calendar.dateComponents([.year, .month, .day], from: noon)
            guard weekdays.contains(calendar.component(.weekday, from: noon)) else { return nil }
            (time.hour, time.minute) = (hour, minute)
            guard let date = calendar.date(from: time), date > now else { return nil }
            return Request(id: "breathe-\(day)", time: time)
        }
    }
}

/// The notifications of the iPhone, or a stand-in for tests.
@MainActor public protocol ReminderCenter {
    func permission() async -> ReminderKeeper.Permission
    /// Shows the question of the system, if it was never asked.
    func ask() async -> Bool
    func add(_ request: ReminderPlan.Request) async throws
    /// Both those that wait and those already delivered. The iPhone may need a moment for it.
    func removeAll() async
    /// How many wait or are still shown.
    func remaining() async -> Int
}

/// Keeps the notifications in step with the plan. Nothing is asked or planned before the user turns it on.
@MainActor @Observable
public final class ReminderKeeper {
    public enum Permission: Hashable, Sendable { case notAsked, allowed, denied }

    public private(set) var plan: ReminderPlan { didSet { if plan != oldValue { save(plan) } } }
    /// Turned on here, but the iPhone doesn't let PulseMood show notifications.
    public private(set) var isBlocked = false
    public private(set) var hasFailed = false
    private let center: any ReminderCenter
    private let save: (ReminderPlan) -> Void
    /// Changes follow each other, each with the newest plan. Two at once could leave old ones behind.
    private var work: Task<Void, Never>?

    public init(_ plan: ReminderPlan, center: any ReminderCenter, save: @escaping (ReminderPlan) -> Void) {
        (self.plan, self.center, self.save) = (plan, center, save)
    }

    public func turnOn(now: @escaping @MainActor () -> Date = { .now }) async {
        plan.isOn = true
        let isAllowed = await center.ask()
        // It may have been turned off while the question was open.
        guard plan.isOn else { return }
        guard isAllowed else {
            (plan.isOn, isBlocked) = (false, true)
            return await apply(now: now)
        }
        isBlocked = false
        await apply(now: now)
    }

    public func turnOff() async {
        (plan.isOn, plan.pausedDay, isBlocked) = (false, nil, false)
        await apply()
    }

    public func change(hour: Int, minute: Int, weekdays: Set<Int>, now: @escaping @MainActor () -> Date = { .now }) async {
        (plan.hour, plan.minute, plan.weekdays) = (hour, minute, weekdays)
        await apply(now: now)
    }

    /// For one day only. It ends by itself.
    public func pause(_ day: LocalDay?, now: @escaping @MainActor () -> Date = { .now }) async {
        plan.pausedDay = day
        await apply(now: now)
    }

    /// Whether the user ever set anything here.
    public var hasSettings: Bool { plan != ReminderPlan() }

    /// With "Delete saved data". Also forgets the time. False if the iPhone still has one afterwards: then it has to be tried again.
    public func deleteAll() async -> Bool {
        (plan, isBlocked) = (ReminderPlan(), false)
        await apply()
        return !hasFailed
    }

    /// When the app opens or the time zone changes. Notices permission that was taken away or given in Settings.
    /// Also when it is turned off: the app may have been ended before the old ones were gone.
    public func refresh(now: @escaping @MainActor () -> Date = { .now }) async { await apply(now: now) }

    /// Needs no permission. The iPhone removes them a moment later, so this looks whether they are gone.
    private func clear() async -> Bool {
        for wait in [0, 50, 200, 500] {
            if wait > 0 { try? await Task.sleep(for: .milliseconds(wait)) }
            await center.removeAll()
            if await center.remaining() == 0 { return true }
        }
        return false
    }

    private func apply(now: @escaping @MainActor () -> Date = { .now }) async {
        let before = work
        let mine = Task {
            await before?.value
            hasFailed = await !clear()
            guard plan.isOn else { return }
            isBlocked = await center.permission() != .allowed
            guard !isBlocked else { return }
            for request in plan.requests(after: now(), in: .current) {
                // Changed meanwhile: the next one in line starts again.
                guard plan.isOn else { return }
                do { try await center.add(request) } catch { hasFailed = true }
            }
        }
        work = mine
        await mine.value
    }
}
