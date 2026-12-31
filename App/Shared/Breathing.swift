import PulseMoodCore
import SwiftUI

extension BreathingPace.Phase {
    var name: LocalizedStringResource { self == .breatheIn ? "Breathe in" : "Breathe out" }
}

extension BreathingSession {
    /// Setting the time of day doesn't change it, and it goes on while the device sleeps.
    static var clock: TimeInterval { Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000 }

    /// Until the exercise is over. VoiceOver says each phase.
    func follow(show: (BreathingPace.Moment?) -> Void) async {
        var step: Int?
        while isRunning, !Task.isCancelled {
            tick(at: Self.clock)
            let moment = moment(at: Self.clock)
            if let moment, moment.step != step { AccessibilityNotification.Announcement(String(localized: moment.phase.name)).post() }
            step = moment?.step
            show(moment)
            try? await Task.sleep(for: .milliseconds(100))
        }
        if !isRunning { show(nil) }
    }
}

/// Grows and shrinks with the breath. Still with Reduce Motion and on a dimmed screen, where words and taps are enough.
struct BreathingShape: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isLuminanceReduced) private var isDimmed
    let session: BreathingSession

    var body: some View {
        let isStill = reduceMotion || isDimmed
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !session.isRunning || isStill)) { _ in
            let openness = isStill ? 0.5 : session.moment(at: BreathingSession.clock)?.openness ?? 0.5
            ZStack {
                Circle().fill(Color.accentColor.opacity(0.15))
                Circle().fill(Color.accentColor.opacity(0.45)).scaleEffect(0.35 + 0.65 * openness)
            }
        }
        .accessibilityHidden(true)
    }
}
