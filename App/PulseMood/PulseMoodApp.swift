import PulseMoodCore
import SwiftUI
import UserNotifications

@main
struct PulseMoodApp: App {
    enum Screen: String { case today, trends, mood, data }

    @Environment(\.scenePhase) private var scenePhase
    @State private var model = AuditModel()
    private let taps = ReminderTaps.shared
    @State private var screen = PulseMoodApp.startScreen
    @State private var dataPath = PulseMoodApp.startPage.map { [$0] } ?? []

    init() {
        // Before the start is over, so that a tap that opened the app isn't missed.
        UNUserNotificationCenter.current().delegate = ReminderTaps.shared
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $screen) {
                Tab("Today", systemImage: "sun.horizon", value: Screen.today) {
                    TodayView { (screen, dataPath) = (.data, [.overview]) }
                }
                Tab("Trends", systemImage: "chart.xyaxis.line", value: Screen.trends) { TrendsView() }
                Tab("Mood", systemImage: "square.and.pencil", value: Screen.mood) { MoodView() }
                Tab("Data", systemImage: "heart.text.square", value: Screen.data) { DataView(path: $dataPath) }
            }
            .sheet(item: $model.explaining) { topic in
                if let report = model.report {
                    ExplanationView(topic: topic, report: report, isSampleData: model.isSampleData)
                }
            }
            .environment(model)
            .environment(model.reminders)
            .environment(taps)
            #if DEBUG
            // The narrowest iPhone, for the screenshot step.
            .frame(width: UserDefaults.standard.bool(forKey: "narrow") ? 320 : nil)
            #endif
            .task { await start() }
            .onChange(of: scenePhase, initial: true) { _, phase in
                // Inactive counts as away: the iPhone may be about to lock.
                if phase == .active { model.resume() } else { model.pause() }
                if phase == .active { Task { await model.reminders.refresh() } }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                Task { await model.reminders.refresh() }
            }
            .onChange(of: taps.wantsToBreathe) { _, wants in if wants { screen = .today } }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
                model.lock()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
                model.unlock()
            }
        }
    }

    private func start() async {
        #if DEBUG
        // Set by the screenshot step in .github/workflows/app.yml.
        if UserDefaults.standard.bool(forKey: "sampleData") {
            model.moods.open()
            await model.useSampleData()
            model.explaining = UserDefaults.standard.string(forKey: "explain").flatMap(ExplanationTopic.init)
            model.previewingCalibration = UserDefaults.standard.bool(forKey: "calibration")
            return
        }
        #endif
        await model.loadSaved()
        #if DEBUG && targetEnvironment(simulator)
        // Runs the first few `-fakeReads` without taps, for the same screenshot step.
        for _ in 0..<UserDefaults.standard.integer(forKey: "autoRead") { await model.readHealth() }
        #endif
    }

    private static var startScreen: Screen {
        #if DEBUG
        if let name = UserDefaults.standard.string(forKey: "screen"), let screen = Screen(rawValue: name) { return screen }
        #endif
        return startPage == nil ? .today : .data
    }

    /// The tests can also start with one of the pages in Data.
    private static var startPage: DataPage? {
        #if DEBUG
        if let name = UserDefaults.standard.string(forKey: "screen") { return DataPage(rawValue: name) }
        #endif
        return nil
    }
}
