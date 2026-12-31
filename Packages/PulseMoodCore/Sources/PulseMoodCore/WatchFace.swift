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

    /// Everything until the end, planned in advance: at noon nobody has to take the result away.
    public static func plan(_ data: Data?, from now: Date) -> [Moment] {
        // A clock set back must not keep it alive.
        guard let data, let c = try? JSONDecoder().decode(Self.self, from: data), c.version == version, now < c.until, now > c.madeAt.addingTimeInterval(-3600) else {
            return [Moment(from: now, shown: nil)]
        }
        var plan = [Moment(from: now, shown: Shown(content: c, isDated: now >= c.datedFrom))]
        if now < c.datedFrom, c.datedFrom < c.until { plan.append(Moment(from: c.datedFrom, shown: Shown(content: c, isDated: true))) }
        return plan + [Moment(from: c.until, shown: nil)]
    }
}

/// Keeps the watch face in step with the Watch app. It never shows what the app wouldn't.
@MainActor
public final class FacePublisher {
    private let file: any TodayFile
    private let draw: () -> Void

    /// `draw` asks the system to draw the watch face again. That is limited, so it happens only after a change.
    public init(file: any TodayFile, draw: @escaping () -> Void) { (self.file, self.draw) = (file, draw) }

    public func update(_ page: WatchKeeper.Page, isOn: Bool, hasCharacter: Bool) {
        // Not known yet. What is there ends by itself, and a moment later it is known.
        if isOn, page == .starting { return }
        guard isOn, case .result(let snapshot) = page, let content = FaceContent(snapshot, hasCharacter: hasCharacter), let data = try? JSONEncoder().encode(content) else { return clear() }
        if let old = try? file.load(), (try? JSONDecoder().decode(FaceContent.self, from: old)) == content { return }
        do {
            try file.save(data)
            draw()
        } catch {
            // Rather nothing than an older one.
            clear()
        }
    }

    private func clear() {
        // If it can't be read, something may be there.
        if case .success(let old) = Result(catching: { try file.load() }), old?.isEmpty ?? true { return }
        // Without its content it can't be shown either.
        do { try file.delete() } catch { try? file.save(Data()) }
        draw()
    }
}
