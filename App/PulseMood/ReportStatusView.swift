import PulseMoodCore
import SwiftUI

/// Top of every results screen: how old these results are, and what the latest read lacked.
struct ReportStatusSection: View {
    @Environment(AuditModel.self) private var model
    let report: AuditReport

    var body: some View {
        Section {
            if model.isSampleData {
                SampleNote()
            } else if let saved = model.saved {
                Explainable(topic: .reportStatus) { status(saved) }
                if !report.noLongerReadable.isEmpty {
                    Explainable(topic: .reportStatus) {
                        Label { Text(report.partialNotice(.app)) } icon: { warningIcon }
                    }
                }
            }
            ExplanationHint()
        }
    }

    @ViewBuilder private func status(_ saved: SavedAudit) -> some View {
        let read = saved.readAt.formatted(date: .abbreviated, time: .shortened)
        if let failed = saved.failedAttempt {
            let tried = failed.date.formatted(date: .abbreviated, time: .shortened)
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Last report, not new results").font(.headline)
                    Text("Read from Health on \(read).")
                    switch failed.outcome {
                    case .noData: Text("The read on \(tried) found no readable data.")
                    case .error: Text("The read on \(tried) didn't finish.")
                    }
                }
            } icon: { warningIcon }
        } else if model.isFresh, !report.noLongerReadable.isEmpty {
            Label("Read from Health on \(read), but not everything.", systemImage: "circle.lefthalf.filled")
        } else if model.isFresh {
            Label("Read from Health on \(read).", systemImage: "checkmark.circle")
        } else {
            Label("Saved report, read from Health on \(read). Read again to update it.", systemImage: "clock.arrow.circlepath")
        }
    }

    private var warningIcon: some View { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
}
