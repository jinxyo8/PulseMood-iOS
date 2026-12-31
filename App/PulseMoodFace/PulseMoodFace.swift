import PulseMoodCore
import SwiftUI
import WidgetKit

/// The last result on the watch face, if that is turned on in the Watch app. It only draws what the app has left for it.
@main
struct PulseMoodFace: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PulseMoodFace", provider: Provider()) { entry in
            FaceEntryView(entry: entry).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName(Text(verbatim: "PulseMood"))
        .description(Text("Your last result, if you turn it on in PulseMood on this Watch."))
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}

private struct Entry: TimelineEntry {
    let date: Date
    let shown: FaceContent.Shown?
}

private struct FaceEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View { FaceView(shown: entry.shown, family: family) }
}

private struct Provider: TimelineProvider {
    /// The gallery and the first moment never show a result.
    func placeholder(in context: Context) -> Entry { Entry(date: .now, shown: nil) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : plan().entries[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let plan = plan()
        completion(Timeline(entries: plan.entries, policy: plan.again.map { .after($0) } ?? .never))
    }

    private func plan() -> (entries: [Entry], again: Date?) {
        let plan = FaceContent.plan(FaceStore().reading, from: .now)
        return (plan.moments.map { Entry(date: $0.from, shown: $0.shown) }, plan.again)
    }
}
