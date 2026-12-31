import Foundation
import Observation

/// Decides what the iPhone sends to the Watch. Nothing goes there before the user turns it on.
/// The app does the sending. What it is given replaces whatever is still waiting.
@MainActor @Observable
public final class WatchSender {
    public struct Settings: Codable, Hashable, Sendable {
        public var isOn = false
        /// The Watch may still have something that must go. Kept until a deletion was handed over, also through a restart.
        public var mustClear = false

        public init() {}
    }

    public private(set) var settings: Settings { didSet { if settings != oldValue { keep(settings) } } }
    public var isOn: Bool { settings.isOn }
    /// Not handed over yet, because there was no connection to the system's service. `send` tries again.
    private var waiting: RecoverySnapshot?
    private let keep: (Settings) -> Void
    private let deliver: (Data) throws -> Void

    /// `deliver` throws while nothing can be handed over.
    public init(_ settings: Settings, keep: @escaping (Settings) -> Void, deliver: @escaping (Data) throws -> Void) {
        (self.settings, self.keep, self.deliver) = (settings, keep, deliver)
    }

    /// `current` is the user's own result, never sample data.
    public func turnOn(sending current: RecoverySnapshot?) {
        settings.isOn = true
        if let current { offer(current) }
    }

    /// `cleared` is newer than everything sent before.
    public func turnOff(_ cleared: RecoverySnapshot) {
        settings.isOn = false
        if settings.mustClear { offer(cleared) }
    }

    /// Every change of the result, and every time it is thrown away.
    public func offer(_ next: RecoverySnapshot) {
        guard next.kind == .cleared ? settings.mustClear : isOn, next.replaces(waiting) else { return }
        waiting = next
        send()
    }

    /// Also when the connection is ready, or a Watch was paired. `cleared` is made only if a deletion was lost by a restart.
    public func send(cleared: () -> RecoverySnapshot? = { nil }) {
        if waiting == nil, settings.mustClear, !isOn { waiting = cleared() }
        guard let next = waiting, let data = try? next.encoded() else { return }
        // First, so that a restart right after sending can't forget that there is something to clear.
        if next.kind != .cleared { settings.mustClear = true }
        guard (try? deliver(data)) != nil else { return }
        waiting = nil
        if next.kind == .cleared { settings.mustClear = false }
    }
}

extension RecoverySnapshot {
    /// Under which name it travels from the iPhone to the Watch.
    public static let messageKey = "snapshot"
}

/// What the Watch keeps: the newest thing it was sent, also a deletion. So something older that arrives late never comes back.
@MainActor @Observable
public final class WatchKeeper {
    public private(set) var snapshot: RecoverySnapshot?
    /// The iPhone has a newer version of PulseMood, and what it sent can't be read here.
    public private(set) var needsUpdate = false
    private let file: any TodayFile

    public init(file: any TodayFile) { self.file = file }

    public func open(now: Date) {
        guard snapshot == nil, let data = try? file.load() else { return }
        snapshot = try? RecoverySnapshot.decode(data)
        expire(now: now)
    }

    /// Returns whether anything changed, so that the watch face is only asked to draw again then.
    @discardableResult public func take(_ data: Data, now: Date) -> Bool {
        let next: RecoverySnapshot
        do { next = try RecoverySnapshot.decode(data) } catch is RecoverySnapshot.Newer {
            // It isn't known what it says, so what is here may be wrong by now.
            guard !needsUpdate else { return false }
            needsUpdate = true
            if let snapshot { keep(.cleared(record: snapshot.record, number: snapshot.number, now: now)) }
            return true
        } catch { return false }
        guard next.replaces(snapshot) else { return false }
        needsUpdate = false
        keep(next)
        expire(now: now)
        return true
    }

    /// Noon has passed. The result goes, and only its place in the order stays.
    public func expire(now: Date) {
        guard let old = snapshot, old.kind == .result, old.phase(at: now) == .nothingNew else { return }
        keep(.cleared(record: old.record, number: old.number, now: now))
    }

    /// What the Watch app shows.
    public enum Page: Hashable, Sendable {
        case result(RecoverySnapshot)
        /// The iPhone looked today and found none.
        case noNewNight(RecoverySnapshot)
        /// Never turned on, turned off, deleted or too old. Which of these isn't known here, so it isn't guessed.
        case nothing
        case needsUpdate
    }

    public func page(at now: Date, in zone: TimeZone) -> Page {
        if needsUpdate { return .needsUpdate }
        guard let snapshot else { return .nothing }
        switch snapshot.kind {
        case .result: return snapshot.phase(at: now) == .nothingNew ? .nothing : .result(snapshot)
        // Tomorrow there may be one that the iPhone hasn't looked for yet.
        case .unavailable: return LocalDay(snapshot.madeAt, in: zone) == LocalDay(now, in: zone) ? .noNewNight(snapshot) : .nothing
        case .cleared: return .nothing
        }
    }

    private func keep(_ next: RecoverySnapshot) {
        snapshot = next
        do { try file.save(next.encoded()) } catch {
            // An older one must not come back. If this fails as well, the iPhone's last message is read again at every start.
            try? file.delete()
        }
    }
}
