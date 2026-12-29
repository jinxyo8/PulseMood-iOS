import Foundation
import Observation

/// Calculates trends away from the main thread and holds the latest ones.
/// A calculation that began before the record or a setting changed never shows its result.
@MainActor @Observable
public final class TrendsKeeper {
    public enum Problem: Hashable, Sendable { case noRecord, firstImportUnfinished, failed }

    public private(set) var trends: Trends?
    public private(set) var problem: Problem?
    /// Goes up with every change that makes results out of date. Watch it to know when to calculate again.
    public private(set) var revision = 0
    public private(set) var isCalculating = false
    /// While a deletion is being applied. Nothing is calculated or shown until it ends.
    public private(set) var isOnHold = false
    private var finished: Int?
    private var task: Task<Trends?, any Error>?

    public init() {}

    /// Something changed. `clearing` also takes the results off the screen, for changes that remove data.
    public func invalidate(clearing: Bool = false) {
        revision += 1
        task?.cancel()
        if clearing { (trends, problem) = (nil, nil) }
    }

    public func hold() {
        isOnHold = true
        invalidate(clearing: true)
    }

    public func release() {
        isOnHold = false
        invalidate()
    }

    /// Stops for now, for example when the iPhone locks. What is on screen stays.
    public func cancel() { task?.cancel() }

    /// Asks for the calculation again if it was stopped, or if the day has changed.
    public func resume(now: Date, zone: TimeZone) {
        if finished != revision || trends.map({ $0.today != LocalDay(now, in: zone) }) == true { invalidate() }
    }

    /// Does nothing if the results are up to date. `load` returns nil without a record.
    public func update(now: Date, zone: TimeZone, from load: @escaping @Sendable () async throws -> RecordHistory?) async {
        guard !isOnHold, finished != revision else { return }
        let mine = revision
        task?.cancel()
        let work = Task.detached(priority: .userInitiated) { () throws -> Trends? in
            guard let history = try await load() else { return nil }
            try Task.checkCancellation()
            return try Trends.rebuilt(history, now: now, zone: zone)
        }
        task = work
        isCalculating = true
        let result = await withTaskCancellationHandler { await work.result } onCancel: { work.cancel() }
        guard task == work else { return }
        (task, isCalculating) = (nil, false)
        // Also when it was cancelled after its last check.
        guard mine == revision, !work.isCancelled else { return }
        switch result {
        case .success(let made): (trends, problem) = (made, made == nil ? .noRecord : nil)
        case .failure(DailyValues.NotReady.beforeTheRecord): (trends, problem) = (nil, .noRecord)
        case .failure(DailyValues.NotReady.firstImportUnfinished): (trends, problem) = (nil, .firstImportUnfinished)
        case .failure(is CancellationError): return
        case .failure: (trends, problem) = (nil, .failed)
        }
        finished = mine
    }
}
