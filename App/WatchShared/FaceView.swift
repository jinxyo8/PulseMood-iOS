import PulseMoodCore
import SwiftUI
import WidgetKit

/// One place on a watch face. Always words, and the small character beside them. Rules: docs/algorithms/apple-watch.md.
struct FaceView: View {
    @Environment(\.redactionReasons) private var redaction
    let shown: FaceContent.Shown?
    let family: WidgetFamily

    var body: some View {
        // Only the wide place has room for the date of an older night.
        if let shown, !redaction.contains(.privacy), !shown.isDated || family == .accessoryRectangular {
            // All of it is marked, in case the system hides it in its own way.
            result(shown.content, isDated: shown.isDated)
                .privacySensitive()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: label(shown)))
        } else {
            // Hidden, off and empty look the same, so nobody can tell that there is something to hide.
            plain.accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: "PulseMood"))
        }
    }

    private var words: RecoveryTexts { .app }

    private func label(_ shown: FaceContent.Shown) -> String {
        let c = shown.content
        return ([words.night(c.night, isLast: !shown.isDated, locale: .current), words.title(c.state)] + (c.isLimited ? [words.limitedData] : [])).joined(separator: ", ")
    }

    @ViewBuilder private func result(_ c: FaceContent, isDated: Bool) -> some View {
        let mood = Companion.mood(c.state)
        switch family {
        case .accessoryInline:
            Text(verbatim: words.line(c.state, isLimited: c.isLimited))
        case .accessoryRectangular:
            HStack(spacing: 6) {
                if c.hasCharacter { StillCompanion(mood: mood).frame(width: 34, height: 34).widgetAccentable() }
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: words.night(c.night, isLast: !isDated, locale: .current)).font(.caption2).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(.secondary)
                    Text(verbatim: words.title(c.state)).font(.headline).lineLimit(2).minimumScaleFactor(0.7)
                    if c.isLimited { Text(verbatim: words.limitedData).font(.caption2).lineLimit(1).minimumScaleFactor(0.7) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .accessoryCorner:
            Group { if c.hasCharacter { StillCompanion(mood: mood).widgetAccentable() } else { small(c) } }
                .widgetLabel { Text(verbatim: words.line(c.state, isLimited: c.isLimited)) }
        default:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    if c.hasCharacter { StillCompanion(mood: mood).frame(width: 18, height: 18).widgetAccentable() }
                    small(c)
                }
                // The circle is narrower where the word is.
                .padding(.horizontal, 6)
                .padding(.bottom, c.hasCharacter ? 3 : 0)
            }
        }
    }

    private func small(_ c: FaceContent) -> some View {
        Text(verbatim: words.small(c.state, isLimited: c.isLimited)).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
    }

    @ViewBuilder private var plain: some View {
        switch family {
        case .accessoryInline: Text(verbatim: "PulseMood")
        case .accessoryRectangular:
            HStack(spacing: 6) {
                StillCompanion(mood: .generic).frame(width: 34, height: 34).widgetAccentable()
                Text(verbatim: "PulseMood").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
            }
        case .accessoryCorner: StillCompanion(mood: .generic).widgetAccentable()
        default:
            ZStack {
                AccessoryWidgetBackground()
                StillCompanion(mood: .generic).frame(width: 28, height: 28).widgetAccentable()
            }
        }
    }
}
