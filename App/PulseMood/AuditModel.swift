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

    private struct RemindersLeft: LocalizedError {
        var errorDescription: String? { String(localized: "A reminder couldn't be removed yet.") }
    }

    struct DeletionUnfinished: LocalizedError {
        let reason: any Error
        var errorDescription: String? {
            String(localized: "Couldn't delete the saved data. \(reason.localizedDescription)")
        }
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
    private let updates = ForegroundTask()
    private var hasStarted = false
    /// The user agreed to a record, but it couldn't be started yet.
    private var startsRecord = false
    /// True while readings deleted in Health may still be in the report on screen.
    private(set) var isSharingPaused = false
    /// The user asked to delete everything and it isn't finished. Nothing is opened, read or recorded before it is.
    private(set) var isDeletionPending = false

    /// Made from the record. Calculated only while the Trends screen is open, and never saved.
    let trends = TrendsKeeper()
    /// What Today shows. Saved, so that it is there at once the next time.
    let today = TodayKeeper(file: TodayStore(), last: UserDefaults.standard.decoded("snapshotPlace") ?? .init()) {
        UserDefaults.standard.encode($0, "snapshotPlace")
    }
    /// Sends that to the Apple Watch, once the user has turned it on.
    let watch = WatchConnection()
    private var sampleHistory: RecordHistory?

    /// Separate from everything about Health. It is here only because "Delete saved data" ends it too.
    let reminders: ReminderKeeper = {
        #if DEBUG && targetEnvironment(simulator)
        let fake: (any ReminderCenter)? = FakeReminders()
        let center = fake ?? SystemReminders()
        #else
        let center: any ReminderCenter = SystemReminders()
        #endif
        return ReminderKeeper(UserDefaults.standard.decoded("reminder") ?? .init(), center: center) { UserDefaults.standard.encode($0, "reminder") }
    }()

    /// What the user writes down. It has its own file and touches nothing that is measured.
    let moods: MoodKeeper = {
        #if DEBUG && targetEnvironment(simulator)
        if UserDefaults.standard.bool(forKey: "sampleNotes") { return MoodKeeper(SampleNotes(), isMadeUp: true) }
        #endif
        return MoodKeeper(MoodStore())
    }()

    private var snapshot: HealthSnapshot?
    private let parameters = AuditParameters()
    private var watchChoice = WatchChoice.automatic
    /// Read from the record once. After that, or after a tap, the value above is the newest.
    private var isChoiceRestored = false
    private var unsavedChoices = UnsavedChoices()
    /// The record couldn't take the last choice of a main watch. The next update tries again.
    private(set) var choiceSaveFailed = false
    private let reader = HealthKitReader()
    private let store = LocalStore()
    private let records = RecordStore(folder: .applicationSupportDirectory.appending(path: "Record", directoryHint: .isDirectory))
    private var cleaner: ReportCleaner { ReportCleaner(file: store, records: records) }
    #if DEBUG && targetEnvironment(simulator)
    private var fakeReads = FakeReads()
    #endif

    init() {
        today.onChange = { [watch] in watch.sender.offer($0, now: .now) }
        watch.current = { [weak self] in self?.ownResult }
    }

    /// Never sample data, and nothing while everything is being deleted.
    private var ownResult: RecoverySnapshot? { isSampleData || isDeletionPending || store.isDeleting ? nil : today.snapshot }

    func showOnWatch(_ on: Bool) {
        if on {
            // The switch may have been off since this result was made. With a new number it counts as newer than the deletion.
            watch.turnOn(sending: ownResult == nil ? nil : today.renewed(now: .now))
        } else {
            watch.turnOff(today.cleared(now: .now))
        }
    }

    var isWorking: Bool { if case .working = phase { true } else { false } }
    var isUpdatingRecord: Bool { updates.isRunning }
    var hasSavedData: Bool { report != nil || recordInfo != nil || recordFailed || isDeletionPending || reminders.hasSettings || watch.sender.isOn || moods.hasSomething }

    func loadSaved() async {
        guard report == nil, !isWorking else { return }
        // Not before an unfinished deletion is done.
        if !store.isDeleting {
            today.open(now: .now)
            moods.open()
        }
        watch.startIfNeeded()
        await showLastReport()
        hasStarted = true
        trends.invalidate()
        await updateRecord()
    }

    private func showLastReport() async {
        await perform(String(localized: "Opening the last audit")) {
            try await self.finishDeletion()
            await self.refreshRecordInfo()
            guard let saved = try await self.cleaner.open() else { return }
            try await self.restoreWatchChoice()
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
            try await self.finishDeletion()
            // Opening it can fail while the phone is locked, so try again before comparing.
            if self.saved == nil { self.saved = try? await self.cleaner.open() }
            try? await self.restoreWatchChoice()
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
        await analyze(audit.snapshot, saved: audit, choice: watchChoice)
        saved = audit
        leaveSampleData()
        self.isFresh = isFresh
    }

    // MARK: On-device record

    /// Called when the app comes to the front. Anything that couldn't happen while it was away happens now.
    func resume() {
        // At once, not in the task: the app may be left again before that runs.
        updates.update(isActive: true, isUnlocked: UIApplication.shared.isProtectedDataAvailable)
        trends.resume(now: .now, zone: .current)
        // The file can't be read while the iPhone is locked.
        if hasStarted, !store.isDeleting { moods.open() }
        Task { await catchUp() }
    }

    private func catchUp() async {
        guard hasStarted else { return }
        if report == nil || isDeletionPending, !isWorking { await showLastReport() }
        if startsRecord, !isWorking { await startRecord() }
        await updateRecord()
    }

    /// Nothing is recorded while the app is away. The next update continues where this one stopped.
    func pause() {
        updates.update(isActive: false)
        trends.cancel()
    }

    /// The files are about to be locked with the iPhone.
    func lock() {
        updates.update(isUnlocked: false)
        trends.cancel()
    }

    func unlock() {
        // Otherwise, coming to the front does the same.
        if updates.isActive { resume() }
    }

    private func startRecord() async {
        guard updates.mayRun, !isDeletionPending else { return }
        do {
            try await records.begin(at: .now, zone: .current)
            startsRecord = false
            trends.invalidate()
            await saveWatchChoices()
        } catch {
            recordFailed = true
        }
        await refreshRecordInfo()
    }

    /// Runs when the app opens or comes back, and after a read. One at a time.
    func updateRecord() async {
        guard hasStarted, !isWorking, recordInfo != nil || recordFailed else { return }
        await updates.run { await self.runRecordUpdate() }
    }

    private func runRecordUpdate() async {
        if recordInfo == nil { await refreshRecordInfo() }
        guard recordInfo != nil, !isDeletionPending, !Task.isCancelled else { return }
        defer {
            recordProgress = nil
            // Whatever was stored or removed, also if this was stopped halfway. A pending deletion releases it itself.
            if !isDeletionPending { trends.release() }
        }
        recordProgress = String(localized: "Updating the record")
        // Only if it couldn't be read before the report was made.
        let choice = watchChoice
        try? await restoreWatchChoice()
        if watchChoice != choice, !isSampleData { await replaceReport(with: saved) }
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
            // The app may have been left during that.
            try Task.checkCancellation()
            try await noteSettings()
        } catch {
            if !Task.isCancelled { recordFailed = true }
        }
        await refreshRecordInfo()
    }

    /// Takes deleted readings out of the saved report, also when none is on screen. If that fails, the
    /// report goes from the screen too: it may hold what was deleted. It is opened again once it is clean.
    private func cleanReport() async {
        guard !isDeletionPending else { return }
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
    private func pauseSharing(for deleted: Set<UUID>) throws {
        try discardToday()
        guard saved?.snapshot.records.contains(where: { deleted.contains($0.id) }) == true else { return }
        isSharingPaused = true
        if !isSampleData { previewingCalibration = false }
    }

    /// Before the record changes. It must be gone from the disk by then, or a restart could bring it back.
    /// Nothing is calculated until the update ends, so an old one can't be saved again either.
    private func discardToday() throws {
        if !isSampleData { trends.hold() }
        try today.discard(keepingScreen: isSampleData)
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
            willDelete: { try await self.pauseSharing(for: $0) },
            willChangeAccess: { if TodayKeeper.inputs.contains($0) { try await self.discardToday() } })
    }

    private func showRecordProgress(_ metric: MetricType) {
        recordProgress = String(localized: "Updating the record: \(metric.name(.app))")
    }

    private func replaceReport(with cleaned: SavedAudit?) async {
        guard !isDeletionPending else { return }
        saved = cleaned
        while isWorking, !isDeletionPending { try? await Task.sleep(for: .milliseconds(100)) }
        guard !isDeletionPending, !isSampleData else { return }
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
        await saveWatchChoices()
        guard updates.mayRun, !isDeletionPending, !isSampleData, let report else { return }
        var settings: [SettingChange.Name: String] = [.parameterVersion: parameters.parameterVersion,
                                                      .timeZone: TimeZone.current.identifier]
        settings[.mainWatch] = WatchInUse(report).note
        try await records.note(settings, at: .now)
    }

    /// Without a record there is nothing to restore, and the choice lasts until the app closes.
    private func restoreWatchChoice() async throws {
        guard !isChoiceRestored, try await records.info() != nil else { return }
        let log = try await records.settingLog()
        // The user may have chosen meanwhile.
        guard !isChoiceRestored else { return }
        watchChoice = WatchChoice(asOf: .distantFuture, in: log)
        isChoiceRestored = true
    }

    /// Notes every choice with the time it was made. If that fails, they are kept and the user is told.
    private func saveWatchChoices() async {
        let made = unsavedChoices.changes
        guard !made.isEmpty, !isDeletionPending else { return }
        do {
            guard try await records.info() != nil else { return }
            #if DEBUG && targetEnvironment(simulator)
            if UserDefaults.standard.bool(forKey: "failNotes") { throw CocoaError(.fileWriteUnknown) }
            #endif
            guard updates.mayRun else { throw CancellationError() }
            // Until it is stored, a calculation would still use the watch from before.
            if !isSampleData { trends.hold(.watchChoice) }
            defer { if trends.isOnHold { trends.release(.watchChoice) } }
            try today.discard(keepingScreen: isSampleData)
            try await records.note(made)
            unsavedChoices.remove(made)
            choiceSaveFailed = false
        } catch {
            choiceSaveFailed = !unsavedChoices.isEmpty
        }
    }

    /// Runs again on the same frozen data with another main watch.
    func chooseMainWatch(_ choice: WatchChoice) async {
        guard let snapshot, !isWorking else { return }
        // A choice made on sample data only changes what is on screen.
        if !isSampleData {
            try? today.discard()
            watchChoice = choice
            isChoiceRestored = true
            unsavedChoices.add(choice, at: .now)
        }
        let audit = isSampleData ? nil : saved
        await perform(String(localized: "Analyzing")) {
            // First, so that a choice on screen is a saved one, or marked as not saved.
            await self.saveWatchChoices()
            await self.analyze(snapshot, saved: audit, choice: choice)
        }
        try? await noteSettings()
        if !isSampleData { trends.invalidate() }
    }

    /// Once the mark is on disk, everything made from the old report goes, whether or not the files can be deleted now.
    func deleteEverything() async {
        guard !isWorking else { return }
        await perform(String(localized: "Deleting")) {
            do { try self.cleaner.startDeleting() } catch { throw DeletionUnfinished(reason: error) }
            self.isDeletionPending = true
            self.trends.hold()
            self.moods.close()
            try? self.today.discard()
            self.clearReport()
            self.updates.cancel()
            try await self.finishDeletion()
        }
    }

    /// Also finishes what an earlier try or an earlier launch left. Throws while something can't be deleted.
    private func finishDeletion() async throws {
        guard store.isDeleting else { return }
        isDeletionPending = true
        trends.hold()
        moods.close()
        try? today.discard()
        startsRecord = false
        showOnWatch(false)
        let remindersAreGone = await reminders.deleteAll()
        do {
            // The record first: from here on, an update that is still running can't store anything. Its last
            // step may still write the report, so wait for it before deleting that.
            try? await records.deleteAll()
            await updates.waitUntilDone()
            recordInfo = nil
            unavailableInRecord = []
            recordFailed = false
            // Only then is the mark removed that makes the app try again after a restart.
            guard remindersAreGone else { throw RemindersLeft() }
            try await cleaner.finishDeleting()
        } catch {
            throw DeletionUnfinished(reason: error)
        }
        watchChoice = .automatic
        isChoiceRestored = false
        unsavedChoices = UnsavedChoices()
        choiceSaveFailed = false
        isSharingPaused = false
        isDeletionPending = false
        moods.open()
        trends.release()
    }

    private func clearReport() {
        previewingCalibration = false
        explaining = nil
        snapshot = nil
        report = nil
        calibration = nil
        saved = nil
        isFresh = false
        leaveSampleData()
    }

    private func leaveSampleData() {
        guard isSampleData else { return }
        isSampleData = false
        sampleHistory = nil
        trends.invalidate(clearing: true)
        today.leave()
    }

    // MARK: Trends

    /// Does nothing while the app is away or locked. Coming back asks again.
    func updateTrends() async {
        guard isSampleData || (hasStarted && !isDeletionPending && updates.mayRun) else { return }
        await trends.update(now: .now, zone: .current, from: loadHistory)
        refreshToday()
    }

    /// After a calculation, and at noon and midnight, when another night or none may be the latest.
    func refreshToday() {
        guard !isDeletionPending, !trends.isOnHold else { return }
        if trends.isCurrent, let made = trends.trends, isSampleData || recordInfo != nil {
            today.update(made, record: isSampleData ? nil : recordInfo, now: .now, zone: .current)
        } else if trends.isCurrent, trends.problem == .noRecord, !isSampleData {
            try? today.discard()
        } else {
            today.expire(now: .now)
        }
    }

    /// At midnight, or when the clock was changed, with the screen still open.
    func dayMayHaveChanged() {
        guard isSampleData || updates.mayRun else { return }
        trends.resume(now: .now, zone: .current)
    }

    /// What was known at the end of a day. Nil if there is no answer at the moment. Coming back asks again.
    func knownDay(_ signal: Signal, _ day: LocalDay) async -> Result<Trends.Known, any Error>? {
        await trends.known(signal, on: day, now: .now, mayRun: isSampleData || updates.mayRun, from: loadHistory)
    }

    /// Which suggestions could have been made on their own day. Nil as above.
    func suggestionTimings(_ days: [LocalDay]) async -> Result<[SuggestionCount.Timing], any Error>? {
        await trends.timings(of: days, .proposed, now: .now, mayRun: isSampleData || updates.mayRun, from: loadHistory)
    }

    private var loadHistory: @Sendable () async throws -> RecordHistory? {
        let records = records, sample = isSampleData ? sampleHistory : nil
        #if DEBUG && targetEnvironment(simulator)
        if UserDefaults.standard.bool(forKey: "failTrends") { return { throw CocoaError(.fileReadUnknown) } }
        #endif
        return {
            if let sample { return sample }
            return try await records.history()
        }
    }

    #if DEBUG
    /// For the simulator, which has no Health history. Never written to disk.
    func useSampleData() async {
        await perform(String(localized: "Making sample data")) {
            let days = self.windowDays
            let end = Calendar.current.startOfDay(for: .now), zone = TimeZone.current.identifier
            let (made, history) = await Task.detached {
                (SyntheticData.snapshot(days: days, endingAt: end, timeZoneId: zone), SyntheticData.history(on: .now, zone: .current))
            }.value
            await self.analyze(made, choice: .automatic)
            self.isSampleData = true
            self.sampleHistory = history
            self.trends.invalidate(clearing: true)
            self.today.leave()
        }
    }
    #endif

    private func show(_ message: String) { phase = .working(message) }

    private func analyze(_ snapshot: HealthSnapshot, saved: SavedAudit? = nil, choice: WatchChoice) async {
        show(String(localized: "Analyzing"))
        var chosen = parameters
        chosen.primaryWatchKey = choice.key
        let parameters = chosen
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
