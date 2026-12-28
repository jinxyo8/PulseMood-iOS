import PulseMoodCore
import SwiftUI

struct OverviewView: View {
    @Environment(AuditModel.self) private var model
    @State private var confirmsDelete = false

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            List {
                Section {
                    Picker("History", selection: $model.windowDays) {
                        ForEach([90, 180, 365], id: \.self) { Text("\($0) days").tag($0) }
                    }
                    Button(model.report == nil || model.isSampleData ? "Read Health data" : "Read again") { Task { await model.readHealth() } }
                    #if DEBUG
                    Button("Use sample data") { Task { await model.useSampleData() } }
                    #endif
                    switch model.phase {
                    case .idle: EmptyView()
                    case .working(let message): HStack(spacing: 12) { ProgressView(); Text(message) }
                    case .failed(let message): Label(message, systemImage: "exclamationmark.triangle")
                    }
                } footer: {
                    Text("PulseMood only reads. Your data stays on this iPhone and isn't backed up.")
                }
                .disabled(model.isWorking)

                if let report = model.report {
                    ReportStatusSection(report: report)
                    Section {
                        ForEach(report.availability, id: \.metric) { item in
                            Explainable(topic: .init(item.metric)) { AvailabilityRow(item: item) }
                        }
                    } header: {
                        ExplainedHeader("Data, \(report.firstDay) to \(report.lastDay)", .readingResults)
                    }
                    Section {
                        ForEach(report.sources, id: \.self) { source in
                            SourceRow(source: source) { Task { await model.chooseMainWatch(source) } }
                        }
                    } header: {
                        ExplainedHeader("Devices", .devices)
                    } footer: {
                        Text("When devices overlap, the main watch wins. Tap another watch to use it instead.")
                    }
                    if report.deviceEvents.contains(where: \.needsComparabilityReview) {
                        Section {
                            ForEach(report.deviceEvents.filter(\.needsComparabilityReview), id: \.self) {
                                ValueRow(label: "\($0.watchModel), watchOS \($0.watchOSVersion)",
                                         value: $0.detectedAt.formatted(date: .abbreviated, time: .omitted), topic: .watchChanges)
                            }
                        } header: {
                            ExplainedHeader("Watch changes", .watchChanges)
                        } footer: {
                            Text("Readings before and after a change may not be directly comparable.")
                        }
                    }
                    Section {
                        Button("Delete saved data", role: .destructive) { confirmsDelete = true }
                    }
                    .disabled(model.isWorking)
                }
            }
            .navigationTitle("PulseMood")
            .alert("Delete the saved copy of your Health data?", isPresented: $confirmsDelete) {
                Button("Cancel", role: .cancel) {}
                Button("Delete saved data", role: .destructive) { model.deleteEverything() }
            } message: {
                Text("The originals stay in the Health app.")
            }
        }
    }
}

private struct AvailabilityRow: View {
    let item: MetricAvailability

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(item.metric.name(.app))
                Spacer()
                if item.hasData {
                    Text("\(item.coveredDays) of \(item.daysInRange) days").monospacedDigit().foregroundStyle(.secondary)
                }
            }
            if let first = item.firstSampleDay, let last = item.lastSampleDay {
                Text("\(first) to \(last)").font(.footnote).foregroundStyle(.secondary)
            } else {
                Text(MetricAvailability.noDataNotice(.app)).font(.footnote).foregroundStyle(.secondary)
            }
            if item.daysOutsideReadableRange > 0 {
                Text("\(item.daysOutsideReadableRange) earlier days aren't shared with PulseMood.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct SourceRow: View {
    let source: SourceSummary
    let select: () -> Void

    var body: some View {
        let isWatch = source.deviceModel.hasPrefix("Watch") && source.bundleId.hasPrefix("com.apple.")
        Button(action: select) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(source.deviceModel.isEmpty ? source.bundleId : source.deviceModel)
                    Spacer()
                    if source.isPrimaryWatch { Text("Main watch").font(.footnote).foregroundStyle(.tint) }
                }
                Text("\(source.sampleCount.formatted()) records, \(source.firstDay) to \(source.lastDay)")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .disabled(!isWatch || source.isPrimaryWatch)
    }
}
