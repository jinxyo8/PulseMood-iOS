import Foundation
import Observation
import PulseMoodCore
import PulseMoodIngestion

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

    private var snapshot: HealthSnapshot?
    private var parameters = AuditParameters()
    private let reader = HealthKitReader()
    private let store = LocalStore()
    #if DEBUG && targetEnvironment(simulator)
    private var fakeReads = FakeReads()
    #endif

    var isWorking: Bool { if case .working = phase { true } else { false } }

    func loadSaved() async {
        guard report == nil, !isWorking else { return }
        let store = store
        await perform(String(localized: "Opening the last audit")) {
            guard let saved = try await Task.detached(operation: { try store.load() }).value else { return }
            await self.showSaved(saved, isFresh: false)
        }
    }

    func readHealth() async {
        await perform(String(localized: "Asking for Health access")) {
            let store = self.store
            // Opening it can fail while the phone is locked, so try again before comparing.
            if self.saved == nil { self.saved = try? await Task.detached { try store.load() }.value }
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

    /// Runs again on the same frozen data with a different main watch.
    func chooseMainWatch(_ source: SourceSummary) async {
        guard let snapshot else { return }
        let audit = isSampleData ? nil : saved
        parameters.primaryWatchKey = source.bundleId + "|" + source.deviceModel
        await perform(String(localized: "Analyzing")) { await self.analyze(snapshot, saved: audit) }
    }

    func deleteEverything() {
        do {
            try store.deleteAll()
            snapshot = nil
            report = nil
            calibration = nil
            saved = nil
            isFresh = false
            isSampleData = false
            parameters = AuditParameters()
            phase = .idle
        } catch {
            phase = .failed(String(localized: "Couldn't delete the saved data. \(error.localizedDescription)"))
        }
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
