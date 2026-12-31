import Foundation

/// All that the watch face gets: the result, its night, and when it stops counting. No signals, no reasons and no values.
/// Rules: docs/algorithms/apple-watch.md.
public struct FaceContent: Codable, Hashable, Sendable {
    /// The watch face is part of the app, so another version is never translated, only left out.
    private static let version = 1
    private var version = Self.version
    public let state: OvernightRecovery.State
    public let night: LocalDay
    public let isLimited: Bool
    public let hasCharacter: Bool
    private let madeAt: Date
    private let datedFrom: Date
    private let until: Date

    /// Nil if there is no result to show.
    init?(_ snapshot: RecoverySnapshot, hasCharacter: Bool) {
        guard snapshot.kind == .result, let state = snapshot.state, let night = snapshot.night, let datedFrom = snapshot.datedFrom, let validUntil = snapshot.validUntil else { return nil }
        (self.state, self.night, isLimited, self.hasCharacter) = (state, night, snapshot.certainty == .medium, hasCharacter)
        (madeAt, self.datedFrom, until) = (snapshot.madeAt, datedFrom, min(validUntil, snapshot.expiresAt))
    }

    /// What is seen from a moment on. Nil is the plain face, which looks the same whatever the reason.
    public struct Moment: Hashable, Sendable {
        public let from: Date
        public let shown: Shown?
    }

    public struct Shown: Hashable, Sendable {
        public let content: FaceContent
        /// After midnight. A place too small for the date then shows nothing.
        public let isDated: Bool
    }

    /// For pictures. It comes from nobody's data.
    public static func madeUp(_ state: OvernightRecovery.State, isDated: Bool, hasCharacter: Bool, now: Date) -> Shown? {
        Self(.madeUp(state, isDated: isDated, now: now, zone: .current), hasCharacter: hasCharacter).map { Shown(content: $0, isDated: isDated) }
    }

    /// What the watch face found when it looked.
    public enum Reading: Hashable, Sendable {
        case found(Data?)
        /// Such as before the first unlock. It looks again by itself then, because the app may have nothing to change.
        case failedForNow
        case failed
    }

    /// Everything until the end, planned in advance: at noon nobody has to take the result away.
    /// `again` is when to look again without being asked.
    public static func plan(_ reading: Reading, from now: Date) -> (moments: [Moment], again: Date?) {
        let nothing = [Moment(from: now, shown: nil)]
        guard case .found(let data) = reading else { return (nothing, reading == .failedForNow ? now.addingTimeInterval(15 * 60) : nil) }
        // A clock set back must not keep it alive.
        guard let data, let c = try? JSONDecoder().decode(Self.self, from: data), c.version == version, now < c.until, now > c.madeAt.addingTimeInterval(-3600) else {
            return (nothing, nil)
        }
        var plan = [Moment(from: now, shown: Shown(content: c, isDated: now >= c.datedFrom))]
        if now < c.datedFrom, c.datedFrom < c.until { plan.append(Moment(from: c.datedFrom, shown: Shown(content: c, isDated: true))) }
        return (plan + [Moment(from: c.until, shown: nil)], nil)
    }
}

/// Keeps the watch face in step with the Watch app. It never asks for more than the app itself would show.
@MainActor
public final class FacePublisher {
    private let file: any TodayFile
    private let mark: any TodayFile
    private let draw: () -> Void

    /// `draw` asks the system to draw the watch face again. That is limited, so it happens only after a change.
    /// `mark` says nothing about the user, only that a change was begun. If the app ends in between, the next start finishes it:
    /// otherwise the system would go on showing what it was given before.
    public init(file: any TodayFile, mark: any TodayFile, draw: @escaping () -> Void) { (self.file, self.mark, self.draw) = (file, mark, draw) }

    public func update(_ page: WatchKeeper.Page, isOn: Bool, hasCharacter: Bool) {
        // Not known yet. What is there ends by itself, and a moment later it is known.
        if isOn, page == .starting { return }
        let content: FaceContent? = if isOn, case .result(let snapshot) = page { FaceContent(snapshot, hasCharacter: hasCharacter) } else { nil }
        let isDone = isThere(content)
        if isDone, !isInterrupted { return }
        try? mark.save(Data("begun".utf8))
        // Without a mark that could be saved, the change is still made. While neither writing nor emptying works, it stays begun.
        guard isDone || write(content) else { return }
        draw()
        try? mark.delete()
    }

    private func isThere(_ content: FaceContent?) -> Bool {
        guard case .success(let old) = Result(catching: { try file.load() }) else { return false }
        guard let content else { return old?.isEmpty ?? true }
        return old.flatMap { try? JSONDecoder().decode(FaceContent.self, from: $0) } == content
    }

    /// Not knowing counts as interrupted: drawing once more does no harm.
    private var isInterrupted: Bool {
        switch Result(catching: { try mark.load() }) {
        case .success(let found): found != nil
        case .failure: true
        }
    }

    /// Whether nothing older is left.
    private func write(_ content: FaceContent?) -> Bool {
        if let content, let data = try? JSONEncoder().encode(content), (try? file.save(data)) != nil { return true }
        // Rather nothing than an older one. Without its content it can't be shown either.
        return (try? file.delete()) != nil || (try? file.save(Data())) != nil
    }
}
