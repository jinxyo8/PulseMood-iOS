import PulseMoodCore
import SwiftUI

/// Opens from Today, and with a tap on a reminder.
struct BreathePage: Hashable {}

/// One minute of breathing, and a reminder at a time the user chooses. Neither uses Health.
/// Rules: docs/algorithms/breathing-and-reminders.md.
struct BreatheView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var session = BreathingSession()
    @State private var moment: BreathingPace.Moment?

    var body: some View {
        List {
            Section {
                VStack(spacing: 20) {
                    BreathingShape(session: session).frame(width: 180, height: 180)
                    words
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                if session.isRunning {
                    Button("Stop", role: .cancel) { session.stop() }.frame(maxWidth: .infinity)
                } else {
                    Button(session.state == .ready ? "Start" : "Start again") {
                        moment = nil
                        session.start(at: BreathingSession.clock)
                    }
                        .bold().frame(maxWidth: .infinity)
                }
            } footer: {
                if !session.isRunning { Text("4 seconds in, 6 seconds out, for one minute. PulseMood doesn't save that you did it.") }
            }
            if !session.isRunning { ReminderSection() }
        }
        .navigationTitle("Breathe")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: session.state) { await run() }
        .sensoryFeedback(.impact(weight: .light), trigger: moment?.step) { _, new in new != nil }
        // It doesn't go on in the background, and it doesn't come back by itself.
        .onChange(of: scenePhase) { _, phase in if phase != .active { session.stop() } }
        .onDisappear { session.stop() }
    }

    @ViewBuilder private var words: some View {
        VStack(spacing: 6) {
            switch session.state {
            case .running:
                if let moment {
                    Text(moment.phase.name).font(.title2.bold())
                    Text(verbatim: "\(moment.secondsLeft)").font(.title3).monospacedDigit().accessibilityHidden(true)
                    Text("Round \(moment.round) of \(session.pace.rounds)").font(.subheadline).foregroundStyle(Color.explanation)
                }
            case .ready:
                Text("Breathe comfortably. Follow the rhythm only if it feels natural. Stop at any time.")
            case .stopped:
                Text("Stopped. You can start again whenever you like.")
            case .finished:
                Text("The minute is over.")
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("breathingWords")
    }

    private func run() async {
        UIApplication.shared.isIdleTimerDisabled = session.isRunning
        defer { UIApplication.shared.isIdleTimerDisabled = false }
        _ = await session.follow { moment = $0 }
    }
}

private struct ReminderSection: View {
    @Environment(ReminderKeeper.self) private var reminders
    @Environment(\.openURL) private var openURL

    var body: some View {
        let plan = reminders.plan
        Section {
            Toggle("Remind me", isOn: Binding(get: { plan.isOn }, set: { on in Task { if on { await reminders.turnOn() } else { await reminders.turnOff() } } }))
            if plan.isOn {
                DatePicker("Time", selection: time, displayedComponents: .hourAndMinute)
                DisclosureGroup("Weekdays") {
                    ForEach(Self.weekdays, id: \.self) { day in
                        Toggle(isOn: chosen(day)) { Text(verbatim: Calendar.current.weekdaySymbols[day - 1]) }
                    }
                }
                if plan.weekdays.isEmpty { Label("No weekday is chosen, so there are no reminders.", systemImage: "info.circle") }
                let today = LocalDay(.now, in: .current)
                Toggle("Not today", isOn: Binding(get: { plan.pausedDay == today }, set: { off in Task { await reminders.pause(off ? today : nil) } }))
            }
            if reminders.isBlocked {
                Label("The iPhone doesn't let PulseMood show notifications.", systemImage: "bell.slash")
                Button("Open Settings") { if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) } }
            }
            if reminders.hasFailed { Label("Some reminders couldn't be planned. PulseMood tries again the next time you open it.", systemImage: "exclamationmark.triangle") }
        } header: {
            Text("Reminder")
        } footer: {
            Text("A quiet notification at this time. It says nothing about your health and doesn't depend on your data. If you don't open PulseMood for four weeks, the reminders stop.")
        }
    }

    private var time: Binding<Date> {
        let plan = reminders.plan
        return Binding {
            Calendar.current.date(bySettingHour: plan.hour, minute: plan.minute, second: 0, of: .now) ?? .now
        } set: { new in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: new)
            Task { await reminders.change(hour: parts.hour ?? plan.hour, minute: parts.minute ?? plan.minute, weekdays: plan.weekdays) }
        }
    }

    private func chosen(_ day: Int) -> Binding<Bool> {
        let plan = reminders.plan
        return Binding { plan.weekdays.contains(day) } set: { on in
            Task { await reminders.change(hour: plan.hour, minute: plan.minute, weekdays: on ? plan.weekdays.union([day]) : plan.weekdays.subtracting([day])) }
        }
    }

    /// Starting with the first day of the week where the user is.
    private static var weekdays: [Int] { (0..<7).map { (Calendar.current.firstWeekday - 1 + $0) % 7 + 1 } }
}
