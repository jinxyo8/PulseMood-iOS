import PulseMoodCore
import SwiftUI
import WatchKit

/// One minute of breathing with taps on the wrist. It has nothing to do with the result and uses no Health data.
/// Rules: docs/algorithms/breathing-and-reminders.md.
struct BreatheView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.isLuminanceReduced) private var isDimmed
    @State private var session = BreathingSession()
    @State private var moment: BreathingPace.Moment?
    @State private var stayingOn = StayingOn()

    var body: some View {
        ScrollView {
            VStack(spacing: 4) {
                if session.isRunning {
                    BreathingShape(session: session)
                        .frame(width: 64, height: 64)
                        .overlay {
                            if let moment, !isDimmed { Text(verbatim: "\(moment.secondsLeft)").font(.title3).monospacedDigit().accessibilityHidden(true) }
                        }
                }
                words
                if session.isRunning {
                    Button("Stop", role: .cancel, action: stop).controlSize(.small)
                } else {
                    Button(session.state == .ready ? "Start" : "Start again", action: start)
                    if session.state == .ready {
                        Group {
                            Text("Your wrist can stay down: one tap means in, another means out.")
                            Text("4 seconds in, 6 seconds out, for one minute. PulseMood doesn't save that you did it.")
                        }
                        .font(.footnote).foregroundStyle(Color.explanation)
                    }
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .scenePadding(.horizontal)
        }
        .navigationTitle("Breathe")
        .task(id: session.state) { await run() }
        // With the wrist down it goes on, as long as watchOS keeps the app in front. It ends when the app is left.
        .onChange(of: scenePhase) { _, phase in if phase == .background, !stayingOn.isOn { stop() } }
        .onDisappear(perform: stop)
        .onAppear {
            #if DEBUG
            if UserDefaults.standard.string(forKey: "page") == "breathing", session.state == .ready { start() }
            #endif
        }
    }

    @ViewBuilder private var words: some View {
        switch session.state {
        case .running:
            // A dimmed screen changes too rarely to show the rhythm.
            if isDimmed {
                if stayingOn.isRefused { raised } else { Text("Follow the taps.") }
            } else if let moment {
                VStack(spacing: 0) {
                    Text(moment.phase.name).font(.title3.bold())
                    if stayingOn.isRefused {
                        raised.font(.footnote)
                    } else {
                        Text("Round \(moment.round) of \(session.pace.rounds)").font(.footnote).foregroundStyle(Color.explanation)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        case .ready:
            Text("Breathe comfortably. Follow the rhythm only if it feels natural. Stop at any time.")
        case .stopped:
            Text("Stopped. You can start again whenever you like.")
        case .finished:
            Text("The minute is over.")
        }
    }

    /// watchOS didn't keep the app running, so there would be no taps with the wrist down.
    private var raised: some View { Text("Keep your wrist raised to follow this exercise.") }

    private func start() {
        guard session.start(at: BreathingSession.clock) else { return }
        moment = nil
        stayingOn.start { session.stop() }
    }

    private func stop() {
        session.stop()
        stayingOn.end()
    }

    private func run() async {
        guard session.isRunning else { return }
        let watch = WKInterfaceDevice.current()
        var step: Int?
        let isCompleted = await session.follow { next in
            if let next, next.step != step { watch.play(next.phase == .breatheIn ? .directionUp : .directionDown) }
            step = next?.step
            moment = next
        }
        // Without this, a lowered wrist would never learn that the minute is over.
        if isCompleted { watch.play(.stop) }
        // If another exercise has begun by now, watchOS keeps the app in front for that one.
        if !session.isRunning { stayingOn.end() }
    }
}

/// Asks watchOS to keep the app in front with the wrist down, for the length of the exercise.
/// If watchOS refuses, the exercise still works while the screen is on.
@MainActor @Observable
private final class StayingOn: NSObject, WKExtendedRuntimeSessionDelegate {
    @ObservationIgnored private var session: WKExtendedRuntimeSession?
    @ObservationIgnored private var left: () -> Void = {}
    /// Known only once watchOS has answered.
    private(set) var isRefused = false

    var isOn: Bool { session?.state == .running }

    func start(left: @escaping () -> Void) {
        end()
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "refuses") { return isRefused = true }
        #endif
        self.left = left
        let session = WKExtendedRuntimeSession()
        session.delegate = self
        session.start()
        self.session = session
    }

    func end() {
        left = {}
        isRefused = false
        session?.invalidate()
        session = nil
    }

    nonisolated func extendedRuntimeSessionDidStart(_ session: WKExtendedRuntimeSession) {}
    nonisolated func extendedRuntimeSessionWillExpire(_ session: WKExtendedRuntimeSession) {}

    nonisolated func extendedRuntimeSession(_ session: WKExtendedRuntimeSession, didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason, error: (any Error)?) {
        let ended = ObjectIdentifier(session), isLeft = reason == .resignedFrontmost
        Task { @MainActor in
            // An older one says nothing about the exercise that runs now.
            guard let current = self.session, ObjectIdentifier(current) == ended else { return }
            self.session = nil
            if isLeft || WKApplication.shared().applicationState == .background { left() } else { isRefused = true }
        }
    }
}
