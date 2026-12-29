import Foundation
import Observation
import PulseMoodCore
import PulseMoodIngestion
import PulseMoodStore
import UIKit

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
    private var isInFront = false
    /// The user agreed to a record, but it couldn't be started yet.
    private var startsRecord = false
    /// True while readings deleted in Health may still be in the report on screen.
    private(set) var isSharingPaused = false

    private var snapshot: HealthSnapshot?
    private var parameters = AuditParameters()
    private let reader = HealthKitReader()
    private let store = LocalStore()
    private let records = RecordStore(folder: .applicationSupportDirectory.appending(path: "Record", directoryHint: .isDirectory))
    private var cleaner: ReportCleaner { ReportCleaner(file: store, records: records) }
    #if DEBUG && targetEnvironment(simulator)
    private var fakeReads = FakeReads()
    #endif

    var isWorking: Bool { if case .working = phase { true } else { false } }
    var isUpdatingRecord: Bool { recordTask != nil }
    var hasSavedData: Bool { report != nil || recordInfo != nil || recordFailed }

    func loadSaved() async {
        guard report == nil, !isWorking else { return }
        await showLastReport()
        hasStarted = true
        await updateRecord()
    }

    private func showLastReport() async {
        await perform(String(localized: "Opening the last audit")) {
            if self.store.isDeleting { try await self.deleteFiles() }
            await self.refreshRecordInfo()
            guard let saved = try await self.cleaner.open() else { return }
            await self.showSaved(saved, isFresh: false)
        }
    }

    /// `keepingRecord` is true only after the user agreed to it on this screen.
    func readHealth(keepingRecord: Bool = false) async {
        guard !isUpdatingRecord else { return }
        await readReport()
        guard isFresh, phase == .idle else { return }
        if keepingRecord {
            startsRecord = true
            await startRecord()
        }
        await updateRecord()
    }

    private func readReport() async {
        isFresh = false
        await perform(String(localized: "Asking for Health access")) {
            let store = self.store
            // Opening it can fail while the phone is locked, so try again before comparing.
            if self.saved == nil { self.saved = try? await self.cleaner.open() }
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

    /// Called when the app comes to the front. Anything that couldn't happen while it was away happens now.
    func resume() async {
        isInFront = true
        guard hasStarted else { return }
        if report == nil, !isWorking { await showLastReport() }
        if startsRecord, !isWorking { await startRecord() }
        await updateRecord()
    }

    /// Nothing is recorded in the background. The next update continues where this one stopped.
    func pause() {
        isInFront = false
        recordTask?.cancel()
    }

    private var mayRecord: Bool { isInFront && UIApplication.shared.isProtectedDataAvailable }

    private func startRecord() async {
        guard mayRecord else { return }
        do {
            try await records.begin(at: .now)
            startsRecord = false
        } catch {
            recordFailed = true
        }
        await refreshRecordInfo()
    }

    /// Runs when the app opens or comes back, and after a read. One at a time.
    func updateRecord() async {
        guard hasStarted, !isWorking, mayRecord else { return }
        if let task = recordTask {
            // Coming back while the update that leaving the app stopped is still winding down.
            guard task.isCancelled else { return }
            await task.value
            guard recordTask == task || recordTask == nil, mayRecord else { return }
        }
        if recordInfo == nil, recordFailed { await refreshRecordInfo() }
        guard recordInfo != nil, mayRecord else { return }
        let task = Task { await runRecordUpdate() }
        recordTask = task
        await task.value
        if recordTask == task {
            recordTask = nil
            recordProgress = nil
        }
    }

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
        await cleanReport()
        do {
            try Task.checkCancellation()
            try await records.cleanFiles()
            try await noteSettings()
        } catch {
            if !Task.isCancelled { recordFailed = true }
        }
        await refreshRecordInfo()
    }

    /// Takes deleted readings out of the saved report, also when none is on screen. If that fails, the
    /// report goes from the screen too: it may hold what was deleted. It is opened again once it is clean.
    private func cleanReport() async {
        do {
            let store = store, before = saved
            let current = if let before { before } else { try await Task.detached { try store.load() }.value }
            let cleaned = try await cleaner.clean(current)
            if let before, cleaned?.snapshot.records.count != before.snapshot.records.count {
                await replaceReport(with: cleaned)
            }
        } catch {
            if !Task.isCancelled { recordFailed = true }
            await replaceReport(with: nil)
        }
        isSharingPaused = false
    }

    /// Before a deletion is stored. An open preview closes, because its share buttons hold a finished copy.
    private func pauseSharing(for deleted: Set<UUID>) {
        guard saved?.snapshot.records.contains(where: { deleted.contains($0.id) }) == true else { return }
        isSharingPaused = true
        if !isSampleData { previewingCalibration = false }
    }

    private var changeSource: any ChangeSource {
        #if DEBUG && targetEnvironment(simulator)
        if let fake = FakeChanges() { return fake }
        #endif
        return reader
    }

    private func synchronize(from source: some ChangeSource) async throws {
        try await RecordSync(source: source, storage: records).run(
            progress: { await self.showRecordProgress($0) },
            willDelete: { await self.pauseSharing(for: $0) })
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
            try store.markDeleting(true)
            // The record first: from here on, an update that is still running can't store anything.
            try await records.deleteAll()
            recordInfo = nil
            startsRecord = false
            recordTask?.cancel()
            // Its last step may still write the report, so wait for it before deleting that.
            phase = .idle
            await recordTask?.value
            try await deleteFiles()
            clearReport()
            unavailableInRecord = []
            recordFailed = false
            parameters = AuditParameters()
            phase = .idle
        } catch {
            phase = .failed(String(localized: "Couldn't delete the saved data. \(error.localizedDescription)"))
        }
    }

    private func deleteFiles() async throws {
        try await records.deleteAll()
        try store.deleteAll()
        try store.markDeleting(false)
    }

    private func clearReport() {
        previewingCalibration = false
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
