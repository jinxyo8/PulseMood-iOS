import PulseMoodCore
import SwiftUI

extension ReportLanguage {
    /// The language the system picked for the app. On the iPhone: Settings > Apps > PulseMood > Language.
    static var app: ReportLanguage {
        Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true ? .chinese : .english
    }
}

extension RecoveryTexts {
    static var app: RecoveryTexts { RecoveryTexts(.app) }
}

extension TrendTexts {
    static var app: TrendTexts { TrendTexts(.app, locale: .current) }
}

extension Color {
    /// For explanations: a little stronger than secondary, which is hard to read in small text.
    static let explanation = Color.primary.opacity(0.75)
}

/// The direction of one signal in words, never its value.
struct ReadingRow: View {
    let reading: RecoverySnapshot.Reading

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: TrendTexts.app.name(reading.signal))
                Text(verbatim: RecoveryTexts.app.direction(reading.direction, reading.signal)).font(.subheadline).foregroundStyle(Color.explanation)
            }
            .fixedSize(horizontal: false, vertical: true)
        } icon: {
            // Neither good nor bad, so no colours.
            Image(systemName: symbol).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch reading.direction {
        case .clearlyHigher: "arrow.up"
        case .clearlyLower: "arrow.down"
        case .similar: "equal"
        case nil: "questionmark"
        }
    }
}
