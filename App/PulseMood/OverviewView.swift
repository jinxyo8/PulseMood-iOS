import PulseMoodCore
import SwiftUI

struct OverviewView: View {
    @Environment(AuditModel.self) private var model
    @State private var confirmsDelete = false
    @State private var offersRecord = false

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            List {
                Section {
                    Picker("History", selection: $model.windowDays) {
                        ForEach([90, 180, 365], id: \.self) { Text("\($0) days").tag($0) }
                    }
                    Button(model.report == nil || model.isSampleData ? "Read Health data" : "Read again") {
                        if model.recordInfo == nil { offersRecord = true } else { Task { await model.readHealth() } }
                    }
                    .disabled(model.isUpdatingRecord)
                    .alert("Keep a record on this iPhone?", isPresented: $offersRecord) {
                        Button("Read and keep a record") { Task { await model.readHealth(keepingRecord: true) } }
                        Button("Only read this report") { Task { await model.readHealth() } }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("PulseMood can save up to 365 days of your Health history here. Each time you open the app, it adds what is new and removes what you deleted in Health. The record stays on this iPhone until you delete it. Deleting it changes nothing in Health.")
                    }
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
                    DevicesSection(report: report)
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
                }
                RecordSection()
                if model.hasSavedData {
                    Section {
                        Button("Delete saved data", role: .destructive) { confirmsDelete = true }
                    }
                    .disabled(model.isWorking)
                }
            }
            .navigationTitle("PulseMood")
            .alert("Delete the saved copy of your Health data?", isPresented: $confirmsDelete) {
                Button("Cancel", role: .cancel) {}
                Button("Delete saved data", role: .destructive) { Task { await model.deleteEverything() } }
            } message: {
                Text("This removes the report and the record, and stops recording. The originals stay in the Health app.")
            }
        }
    }
}

private struct DevicesSection: View {
    @Environment(AuditModel.self) private var model
    let report: AuditReport

    var body: some View {
        Section {
            if let missing = report.chosenWatchWithoutData {
                Label {
                    if let used = report.mainWatch {
                        Text("Your main watch, \(missing), has no data in this period. \(used.deviceModel) is used instead.")
                    } else {
                        Text("Your main watch, \(missing), has no data in this period.")
                    }
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
            }
            if model.choiceSaveFailed {
                Label("Your choice of watch isn't saved yet. PulseMood tries again when you come back to the app. If you close the app before that, choose again.",
                      systemImage: "exclamationmark.triangle")
            }
            Group {
                ForEach(report.sources, id: \.self) { source in
                    SourceRow(source: source, isChosen: report.parameters.primaryWatchKey == source.key) {
                        Task { await model.chooseMainWatch(.chosen(source.key)) }
                    }
                }
                if report.isMainWatchChosen {
                    Button("Choose the main watch automatically") { Task { await model.chooseMainWatch(.automatic) } }
                }
            }
            .disabled(model.isWorking)
        } header: {
            ExplainedHeader("Devices", .devices)
        } footer: {
            Text("When devices overlap, the main watch wins. Unless you tap one, it is the watch used last.")
        }
    }
}

/// When the on-device record started and how far it has got. Hidden until there is one.
private struct RecordSection: View {
    @Environment(AuditModel.self) private var model

    var body: some View {
        if model.recordInfo != nil || model.recordFailed {
            Section("On-device record") {
                if let info = model.recordInfo {
                    LabeledContent("Recording since", value: info.startedAt.formatted(date: .abbreviated, time: .shortened))
                }
                if let progress = model.recordProgress {
                    HStack(spacing: 12) { ProgressView(); Text(progress) }
                } else if model.recordFailed {
                    Label("The last update didn't finish. PulseMood tries again the next time you open it.",
                          systemImage: "exclamationmark.triangle")
                } else if let date = model.recordInfo?.lastSync {
                    LabeledContent("Last updated", value: date.formatted(date: .abbreviated, time: .shortened))
                }
                if !model.unavailableInRecord.isEmpty { UnavailableTypes() }
            }
        }
    }
}

struct UnavailableTypes: View {
    @Environment(AuditModel.self) private var model

    var body: some View {
        let names = model.unavailableInRecord.map { $0.name(.app) }.formatted(.list(type: .and, width: .narrow))
        Text("Can't be read now: \(names). Earlier records are kept but not used.")
            .font(.footnote).foregroundStyle(.secondary)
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
    let isChosen: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(source.deviceModel.isEmpty ? source.bundleId : source.deviceModel)
                    Spacer()
                    if source.isPrimaryWatch {
                        (isChosen ? Text("Main watch, chosen by you") : Text("Main watch, automatic"))
                            .font(.footnote).foregroundStyle(.tint)
                    }
                }
                Text("\(source.sampleCount.formatted()) records, \(source.firstDay) to \(source.lastDay)")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .disabled(!source.isAppleWatchHardware || isChosen)
    }
}
