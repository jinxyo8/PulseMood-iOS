import SwiftUI
import WidgetKit

@main
struct Face: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PulseMoodTrial", provider: Provider()) { entry in
            FaceView(snapshot: entry.snapshot).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName(t("PulseMood trial", "PulseMood 试验"))
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}

private struct Entry: TimelineEntry {
    var date: Date
    /// Nil shows the plain shape.
    var snapshot: Snapshot?
}

private struct Provider: TimelineProvider {
    /// The gallery and the first moment never show a result.
    func placeholder(in context: Context) -> Entry { Entry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(entries(preview: context.isPreview)[0]) }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let entries = entries(preview: false)
        Shared.faceRequests.insert(FaceRequest(number: entries[0].snapshot?.number, at: .now), at: 0)
        completion(Timeline(entries: entries, policy: .never))
    }

    /// The end is planned in advance, so the watch face needs nobody to take an old result away.
    private func entries(preview: Bool) -> [Entry] {
        guard !preview, let s = Shared.snapshot, s.word != nil, s.expiresAt > .now else { return [Entry(date: .now)] }
        return [Entry(date: .now, snapshot: s), Entry(date: s.expiresAt)]
    }
}

private struct FaceView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.redactionReasons) private var redaction
    let snapshot: Snapshot?

    var body: some View {
        // Hidden and empty look the same, so nobody can tell that there is something to hide.
        if let snapshot, !redaction.contains(.privacy) {
            // All of it is marked, in case the system hides it in its own way.
            result(snapshot).privacySensitive()
        } else {
            Label("PulseMood", systemImage: "circle.dotted")
                .labelStyle(PlainShape(isWide: family == .accessoryInline || family == .accessoryRectangular))
        }
    }

    @ViewBuilder private func result(_ snapshot: Snapshot) -> some View {
        switch family {
        case .accessoryInline: Label(snapshot.title, systemImage: snapshot.symbol)
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Label(snapshot.title, systemImage: snapshot.symbol).font(.headline)
                Text(t("No. \(snapshot.number)", "第 \(snapshot.number) 条"))
            }
        case .accessoryCorner: Image(systemName: snapshot.symbol).font(.title2).widgetLabel(snapshot.title)
        default: Image(systemName: snapshot.symbol).font(.title2)
        }
    }
}

private struct PlainShape: LabelStyle {
    let isWide: Bool
    func makeBody(configuration: Configuration) -> some View {
        if isWide { HStack { configuration.icon; configuration.title } } else { configuration.icon.font(.title2) }
    }
}
