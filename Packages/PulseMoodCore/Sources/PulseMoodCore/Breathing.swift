import Foundation
import Observation

/// One minute: 4 seconds in, 6 seconds out, six times, without holding the breath. Rules: docs/algorithms/breathing-and-reminders.md.
public struct BreathingPace: Hashable, Sendable {
    public enum Phase: Hashable, Sendable { case breatheIn, breatheOut }

    public struct Moment: Hashable, Sendable {
        /// From 1.
        public var round: Int
        public var phase: Phase
        /// From 0 to 1 within this phase.
        public var progress: Double
        /// Whole seconds until the phase changes, counted down to 1.
        public var secondsLeft: Int
        /// Goes up by one with every change, for taps and announcements.
        public var step: Int { (round - 1) * 2 + (phase == .breatheIn ? 0 : 1) }
        /// How far the shape is open.
        public var openness: Double { phase == .breatheIn ? progress : 1 - progress }
    }

    public var breatheIn = 4.0
    public var breatheOut = 6.0
    public var rounds = 6
    public var length: TimeInterval { (breatheIn + breatheOut) * Double(rounds) }

    public init() {}

    /// Always worked out from the time since the start, so small delays never add up. Nil before the start and after the end.
    public func moment(at elapsed: TimeInterval) -> Moment? {
        guard elapsed >= 0, elapsed < length else { return nil }
        let round = Int(elapsed / (breatheIn + breatheOut)), inRound = elapsed - Double(round) * (breatheIn + breatheOut)
        let isIn = inRound < breatheIn, passed = isIn ? inRound : inRound - breatheIn, whole = isIn ? breatheIn : breatheOut
        return Moment(round: round + 1, phase: isIn ? .breatheIn : .breatheOut, progress: passed / whole, secondsLeft: Int((whole - passed).rounded(.up)))
    }
}

/// One exercise at a time. It never goes on by itself after an interruption, and it keeps no record of having been done.
@MainActor @Observable
public final class BreathingSession {
    public enum State: Hashable, Sendable {
        case ready
        case running(since: TimeInterval)
        /// By the user, or because the app was left.
        case stopped
        case finished
    }

    public private(set) var state = State.ready
    public let pace = BreathingPace()
    private var lastSeen: TimeInterval = 0
    /// Longer without a look at the clock means that the app was suspended.
    static let longestGap: TimeInterval = 3

    public init() {}

    public var isRunning: Bool { if case .running = state { true } else { false } }

    /// `time` comes from a clock that nobody can set. Returns false if one is running already.
    @discardableResult public func start(at time: TimeInterval) -> Bool {
        guard !isRunning else { return false }
        (state, lastSeen) = (.running(since: time), time)
        return true
    }

    public func stop() { if isRunning { state = .stopped } }

    public func moment(at time: TimeInterval) -> BreathingPace.Moment? {
        if case .running(let start) = state { pace.moment(at: time - start) } else { nil }
    }

    /// Follows the exercise that runs now to its end, and never a later one. True if its minute was completed.
    /// `show` gets nil at the end, unless another exercise has begun by then.
    public func follow(clock: () -> TimeInterval, pause: @MainActor () async -> Void, show: (BreathingPace.Moment?) -> Void) async -> Bool {
        guard isRunning else { return false }
        let mine = state
        var isCompleted = false
        while state == mine, !Task.isCancelled {
            let time = clock()
            tick(at: time)
            guard state == mine else { isCompleted = state == .finished; break }
            show(moment(at: time))
            await pause()
        }
        if !isRunning { show(nil) }
        return isCompleted
    }

    /// At least once a second.
    public func tick(at time: TimeInterval) {
        guard case .running(let start) = state else { return }
        if time - lastSeen > Self.longestGap || time < lastSeen {
            state = .stopped
        } else if time - start >= pace.length {
            state = .finished
        }
        lastSeen = time
    }
}
