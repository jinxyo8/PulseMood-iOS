import Foundation
import Observation
import PulseMoodCore
import PulseMoodIngestion
import PulseMoodStore

@MainActor @Observable
final class AuditModel {
    enum Phase: Equatable {
        case idle
        case working(String)
        case failed(String)
    }

    /// Same wording as each empty row, plus where to look. It never guesses at the reason.
    struct NothingReadable: LocalizedError {
        var errorDescription: String? {
            String(localized: "\(MetricAvailability.noDataNotice(.app)). Access is under Settings > Privacy & Security > Health.")
        }
    }

    private(set) var phase = Phase.idle
    private(set) var report: AuditReport?
    private(set) var calibration: Calibration?
    private(set) var isSampleData = false
    /// The real report on disk. It stays when sample data is on screen.
    private(set) var saved: SavedAudit?
    /// True only for results read since the app opened.
    private(set) var isFresh = false
    var windowDays = 90
    /// The explanation being shown, if any.
    var explaining: ExplanationTopic?
    var previewingCalibration = false

    /// The on-device record. Nil until the user agrees to keep one.
    private(set) var recordInfo: RecordInfo?
    /// Types whose records are kept but not used, because nothing of them can be read now.
    private(set) var unavailableInRecord: [MetricType] = []
    private(set) var recordProgress: String?
    private(set) var recordFailed = false
    private var recordTask: Task<Void, Never>?
    private var hasStarted = false

    private var snapshot: HealthSnapshot?
    private var parameters = AuditParameters()
    private let reader = HealthKitReader()
    private let store = LocalStore()
    private let records = RecordStore(folder: .applicationSupportDirectory.appending(path: "Record", directoryHint: .isDirectory))
    #if DEBUG && targetEnvironment(simulator)
    private var fakeReads = FakeReads()
    #endif

    var isWorking: Bool { if case .working = phase { true } else { false } }
    var isUpdatingRecord: Bool { recordTask != nil }
    var hasSavedData: Bool { report != nil || recordInfo != nil || recordFailed }

    func loadSaved() async {
        guard report == nil, !isWorking else { return }
        await perform(String(localized: "Opening the last audit")) {
            await self.refreshRecordInfo()
            guard let saved = try await self.openReport() else { return }
            await self.showSaved(saved, isFresh: false)
        }
        hasStarted = true
        await updateRecord()
    }

    /// `keepingRecord` is true only after the user agreed to it on this screen.
    func readHealth(keepingRecord: Bool = false) async {
        guard !isUpdatingRecord else { return }
        await readReport()
        guard isFresh, phase == .idle else { return }
        if keepingRecord {
            do {
                try await records.begin(at: .now)
            } catch {
                recordFailed = true
            }
            await refreshRecordInfo()
        }
        await updateRecord()
    }

    private func readReport() async {
        isFresh = false
        await perform(String(localized: "Asking for Health access")) {
            let store = self.store
            // Opening it can fail while the phone is locked, so try again before comparing.
            if self.saved == nil { self.saved = try? await self.openReport() }
            do {
                let fresh = try await self.readSnapshot()
                guard !fresh.isEmpty else { throw NothingReadable() }
                let next = SavedAudit(fresh, readAt: .now, after: self.saved)
                try await Task.detached { try store.save(next) }.value
                await self.showSaved(next, isFresh: true)
            } catch {
                await self.keepLastReport(after: error)
                throw error
            }
        }
    }

    private func readSnapshot() async throws -> HealthSnapshot {
        #if DEBUG && targetEnvironment(simulator)
        if let fake = try fakeReads?.next(days: windowDays) { return fake }
        #endif
        try await reader.requestAuthorization()
        return try await reader.snapshot(days: windowDays) { metric in
            await self.show(String(localized: "Reading \(metric.name(.app))"))
        }
    }

    /// A read that brings nothing back must not replace the last report, or leave it looking new.
    private func keepLastReport(after error: any Error) async {
        guard var kept = saved else { return }
        kept.noteFailedAttempt(error is NothingReadable ? .noData : .error, at: .now)
        // If this can't be written, the note still shows until the app closes.
        let store = store, note = kept
        try? await Task.detached { try store.save(note) }.value
        await showSaved(kept, isFresh: false)
    }

    private func showSaved(_ audit: SavedAudit, isFresh: Bool) async {
        await analyze(audit.snapshot, saved: audit)
        saved = audit
        isSampleData = false
        self.isFresh = isFresh
    }

    // MARK: On-device record

    /// The saved report, without anything deleted in Health since. Every way of opening it goes through
    /// here, so a crash between the two clean-ups can't bring a deleted reading back.
    private func openReport() async throws -> SavedAudit? {
        let store = store
        return try await withoutDeletions(Task.detached { try store.load() }.value)
    }

    private func withoutDeletions(_ saved: SavedAudit?) async throws -> SavedAudit? {
        let deleted = try await records.pendingRemovals()
        var cleaned = saved
        if cleaned?.remove(deleted) == true, let next = cleaned {
            let store = store
            if next.snapshot.isEmpty {
                try await Task.detached { try store.deleteAll() }.value
                cleaned = nil
            } else {
                try await Task.detached { try store.save(next) }.value
            }
        }
        try await records.finishRemovals(deleted)
        return cleaned
    }

    /// Runs when the app opens or comes back, and after a read. One at a time.
    func updateRecord() async {
        guard hasStarted, !isWorking else { return }
        if let task = recordTask {
            // Coming back while the update that leaving the app stopped is still winding down.
            guard task.isCancelled else { return }
            await task.value
            guard recordTask == task || recordTask == nil else { return }
        }
        if recordInfo == nil, recordFailed { await refreshRecordInfo() }
        guard recordInfo != nil else { return }
        let task = Task { await runRecordUpdate() }
        recordTask = task
        await task.value
        if recordTask == task {
            recordTask = nil
            recordProgress = nil
        }
    }

    /// The next update continues where this one stopped.
    func pauseRecordUpdate() { recordTask?.cancel() }

    private func runRecordUpdate() async {
        recordProgress = String(localized: "Updating the record")
        do {
            try await synchronize(from: changeSource)
            recordFailed = false
        } catch is CancellationError {
        } catch RecordError.superseded {
            return
        } catch {
            // A query stopped by leaving the app isn't a problem worth showing.
            if !Task.isCancelled { recordFailed = true }
        }
        do {
            let before = saved?.snapshot.records.count
            // A report that couldn't be opened is cleaned when it is.
            if saved != nil {
                let cleaned = try await withoutDeletions(saved)
                if Task.isCancelled, recordInfo == nil { return }
                if cleaned?.snapshot.records.count != before { await replaceReport(with: cleaned) }
            }
            try await noteSettings()
        } catch {
            if !Task.isCancelled { recordFailed = true }
        }
        await refreshRecordInfo()
    }

    private var changeSource: any ChangeSource {
        #if DEBUG && targetEnvironment(simulator)
        if let fake = FakeChanges() { return fake }
        #endif
        return reader
    }

    private func synchronize(from source: some ChangeSource) async throws {
        try await RecordSync(source: source, storage: records).run { metric in
            await self.showRecordProgress(metric)
        }
    }

    private func showRecordProgress(_ metric: MetricType) {
        recordProgress = String(localized: "Updating the record: \(metric.name(.app))")
    }

    private func replaceReport(with cleaned: SavedAudit?) async {
        saved = cleaned
        while isWorking { try? await Task.sleep(for: .milliseconds(100)) }
        guard !isSampleData else { return }
        if let cleaned {
            let fresh = isFresh
            await perform(String(localized: "Analyzing")) { await self.showSaved(cleaned, isFresh: fresh) }
        } else {
            clearReport()
        }
    }

    private func refreshRecordInfo() async {
        do {
            recordInfo = try await records.info()
            unavailableInRecord = try await records.states().filter { $0.unavailableSince != nil }.map(\.metric)
        } catch {
            recordFailed = true
        }
    }

    private func noteSettings() async throws {
        guard !isSampleData, let report else { return }
        var settings: [SettingChange.Name: String] = [.parameterVersion: parameters.parameterVersion,
                                                      .timeZone: TimeZone.current.identifier]
        settings[.mainWatch] = report.sources.first(where: \.isPrimaryWatch).map { $0.bundleId + "|" + $0.deviceModel }
        try await records.note(settings, at: .now)
    }

    /// Runs again on the same frozen data with a different main watch.
    func chooseMainWatch(_ source: SourceSummary) async {
        guard let snapshot else { return }
        let audit = isSampleData ? nil : saved
        parameters.primaryWatchKey = source.bundleId + "|" + source.deviceModel
        await perform(String(localized: "Analyzing")) { await self.analyze(snapshot, saved: audit) }
        try? await noteSettings()
    }

    func deleteEverything() async {
        guard !isWorking else { return }
        show(String(localized: "Deleting"))
        do {
            // The record first: from here on, an update that is still running can't store anything.
            try await records.deleteAll()
            recordInfo = nil
            recordTask?.cancel()
            // Its last step may still write the report, so wait for it before deleting that.
            phase = .idle
            await recordTask?.value
            try store.deleteAll()
            clearReport()
            unavailableInRecord = []
            recordFailed = false
            parameters = AuditParameters()
            phase = .idle
        } catch {
            phase = .failed(String(localized: "Couldn't delete the saved data. \(error.localizedDescription)"))
        }
    }

    private func clearReport() {
        snapshot = nil
        report = nil
        calibration = nil
        saved = nil
        isFresh = false
        isSampleData = false
    }

    #if DEBUG
    /// For the simulator, which has no Health history. Never written to disk.
    func useSampleData() async {
        await perform(String(localized: "Making sample data")) {
            let days = self.windowDays
            let end = Calendar.current.startOfDay(for: .now), zone = TimeZone.current.identifier
            let made = await Task.detached { SyntheticData.snapshot(days: days, endingAt: end, timeZoneId: zone) }.value
            await self.analyze(made)
            self.isSampleData = true
        }
    }
    #endif

    private func show(_ message: String) { phase = .working(message) }

    private func analyze(_ snapshot: HealthSnapshot, saved: SavedAudit? = nil) async {
        show(String(localized: "Analyzing"))
        let parameters = parameters
        (report, calibration) = await Task.detached {
            let data = PreparedData(snapshot: snapshot, parameters: parameters)
            var made = AuditEngine.run(data, noLongerReadable: saved?.noLongerReadable ?? [])
            made.readStatus = saved?.readStatus
            return (made, AuditEngine.calibration(data, report: made))
        }.value
        self.snapshot = snapshot
    }

    private func perform(_ message: String, _ work: () async throws -> Void) async {
        guard !isWorking else { return }
        show(message)
        do {
            try await work()
            phase = .idle
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}
