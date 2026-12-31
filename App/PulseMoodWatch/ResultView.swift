import PulseMoodCore
import SwiftUI

/// The words first, then the small character, then the way to the reasons. Rules: docs/algorithms/apple-watch.md.
struct ResultView: View {
    @Environment(PhoneConnection.self) private var phone
    @Environment(\.scenePhase) private var phase
    /// The wrist is down and the Watch is set to hide sensitive content then.
    @Environment(\.redactionReasons) private var redaction
    @State private var path = ResultView.startPath

    private enum Page { case reasons, breathe, watchFace }

    var body: some View {
        // Checked every minute, so that a night gets its date at midnight and goes at noon while the app stays open.
        TimelineView(.everyMinute) { context in
            let now = max(context.date, .now), page = phone.keeper.page(at: now, in: .current)
            NavigationStack(path: $path) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        if redaction.contains(.privacy) {
                            Hidden()
                        } else {
                            switch page {
                            case .starting: ProgressView().frame(maxWidth: .infinity).padding(.top)
                            case .result(let snapshot): ResultPage(snapshot: snapshot, now: now) { path.append(.reasons) }
                            case .noNewNight(let snapshot):
                                Notice(title: RecoveryTexts.app.noNewNight, snapshot: snapshot, now: now) { Text("Open PulseMood on your iPhone to check again.") }
                            case .nothing:
                                Notice(title: String(localized: "No result here"), snapshot: nil, now: now) {
                                    Text("Open PulseMood on your iPhone to check your latest result and the settings in Data > Apple Watch.")
                                }
                            case .unchecked:
                                Notice(title: String(localized: "Couldn't check"), snapshot: nil, now: now) {
                                    Text("It isn't known whether the last result still counts. Open PulseMood on your iPhone.")
                                }
                            case .needsUpdate:
                                Notice(title: String(localized: "Update needed"), snapshot: nil, now: now) {
                                    Text("Your iPhone has a newer PulseMood. Update it on this Watch to see the result.")
                                }
                            }
                            // Always there, because it doesn't depend on any result.
                            Button("Breathe") { path.append(.breathe) }.controlSize(.small)
                            Button("Watch face") { path.append(.watchFace) }.controlSize(.small)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .scenePadding(.horizontal)
                }
                .navigationDestination(for: Page.self) { opened in
                    switch opened {
                    case .breathe: BreatheView()
                    case .watchFace: WatchFaceView()
                    case .reasons: if redaction.contains(.privacy) { Hidden() } else if case .result(let snapshot) = page { ReasonsView(snapshot: snapshot) }
                    }
                }
            }
            // The reasons go together with their result.
            .onChange(of: page) { _, page in if case .result = page {} else { path.removeAll { $0 == .reasons } } }
            .onChange(of: context.date) { phone.expire() }
        }
        .onChange(of: phase, initial: true) { _, phase in if phase == .active { phone.resume() } }
    }

    private static var startPath: [Page] {
        #if DEBUG
        switch UserDefaults.standard.string(forKey: "page") {
        case "reasons": return [.reasons]
        case "breathe", "breathing": return [.breathe]
        case "watchFace": return [.watchFace]
        default: break
        }
        #endif
        return []
    }
}

private struct ResultPage: View {
    let snapshot: RecoverySnapshot
    let now: Date
    let showReasons: () -> Void

    var body: some View {
        let words = RecoveryTexts.app
        VStack(alignment: .leading, spacing: 4) {
            if let state = snapshot.state, let night = snapshot.night {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: words.night(night, isLast: snapshot.phase(at: now) == .lastNight, locale: .current))
                        .font(.footnote).foregroundStyle(Color.explanation)
                    Text(verbatim: words.title(state)).font(.title3.bold())
                    if snapshot.certainty == .medium { Text(verbatim: words.limitedData).font(.footnote) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                SmallCharacter(snapshot: snapshot, now: now)
                Button("Reasons", action: showReasons).controlSize(.small)
                Updated(snapshot: snapshot, now: now)
            }
        }
    }
}

/// Which signals say so. Directions only, because the Watch gets no measured value.
private struct ReasonsView: View {
    @Environment(PhoneConnection.self) private var phone
    @AppStorage("showsCharacter") private var showsCharacter = true
    let snapshot: RecoverySnapshot

    var body: some View {
        let words = RecoveryTexts.app
        List {
            Section {
                if let state = snapshot.state { Text(verbatim: words.meaning(state)) }
                ForEach(snapshot.causes, id: \.self) { Text(verbatim: words.cause($0)).foregroundStyle(Color.explanation) }
            }
            Section {
                ForEach(snapshot.readings, id: \.signal) { ReadingRow(reading: $0) }
            } footer: {
                Text(verbatim: words.comparedWith)
            }
            Section { Toggle("Show character", isOn: $showsCharacter) }
        }
        .onChange(of: showsCharacter) { phone.updateFace() }
        .navigationTitle("Reasons")
    }
}

/// In place of everything, so that not even the kind of page can be told.
private struct Hidden: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Hidden").font(.title3.bold())
            SmallCharacter(snapshot: nil, now: .now)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// No result to show, and what can be done about it.
private struct Notice<Advice: View>: View {
    let title: String
    let snapshot: RecoverySnapshot?
    let now: Date
    @ViewBuilder let advice: Advice

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: title).font(.title3.bold())
            advice.foregroundStyle(Color.explanation)
            SmallCharacter(snapshot: snapshot, now: now)
            if let snapshot { Updated(snapshot: snapshot, now: now) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct SmallCharacter: View {
    @AppStorage("showsCharacter") private var isShown = true
    let snapshot: RecoverySnapshot?
    let now: Date

    var body: some View {
        if isShown {
            CompanionView(companion: Companion(snapshot, now: now))
                .frame(width: 48, height: 48)
                .frame(maxWidth: .infinity)
        }
    }
}

/// When the iPhone read Health, not when this arrived.
private struct Updated: View {
    let snapshot: RecoverySnapshot
    let now: Date

    var body: some View {
        if let read = snapshot.healthReadAt {
            let time = Calendar.current.isDate(read, inSameDayAs: now) ? read.formatted(date: .omitted, time: .shortened) : read.formatted(date: .abbreviated, time: .shortened)
            Text("Updated \(time)").font(.footnote).foregroundStyle(Color.explanation).fixedSize(horizontal: false, vertical: true)
        }
    }
}
