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
    /// What must be stored before anything is calculated or shown again.
    public enum Hold: Hashable, Sendable { case record, watchChoice }
    private var holds: Set<Hold> = []
    public var isOnHold: Bool { !holds.isEmpty }
    private var finished: Int?
    /// False from the moment something changed until it has been calculated again.
    public var isCurrent: Bool { finished == revision }
    private var task: Task<Trends?, any Error>?
    /// Goes up when looking back was stopped and can be tried again. Watch it like `revision`.
    public private(set) var attempt = 0
    private var wasReplayStopped = false
    private struct Replay { var cancel: () -> Void }
    /// Only the newest one runs.
    private var replay: Replay?
    private var replays = 0

    public init() {}

    /// Something changed. `clearing` also takes the results off the screen, for changes that remove data.
    public func invalidate(clearing: Bool = false) {
        revision += 1
        task?.cancel()
        replay?.cancel()
        if clearing { (trends, problem) = (nil, nil) }
    }

    public func hold(_ reason: Hold = .record) {
        holds.insert(reason)
        invalidate(clearing: true)
    }

    /// One of two reasons ending doesn't end the other.
    public func release(_ reason: Hold = .record) {
        holds.remove(reason)
        invalidate()
    }

    /// Stops for now, for example when the iPhone locks. What is on screen stays.
    public func cancel() {
        task?.cancel()
        guard let replay else { return }
        // Noted now, because the app may be back before the calculation has stopped.
        replay.cancel()
        (self.replay, wasReplayStopped) = (nil, true)
    }

    /// Asks for the calculation again if it was stopped, or if the day has changed.
    public func resume(now: Date, zone: TimeZone) {
        if finished != revision || trends.map({ $0.today != LocalDay(now, in: zone) }) == true { invalidate() }
        if wasReplayStopped { (wasReplayStopped, attempt) = (false, attempt + 1) }
    }

    /// What was known when a day ended, for one page. Nil if it was stopped, or is out of date by now.
    /// `mayRun` is false while the app is away or locked. `resume` asks for it again.
    public func known(_ signal: Signal, on day: LocalDay, now: Date, mayRun: Bool,
                      from load: @escaping @Sendable () async throws -> RecordHistory?) async -> Result<Trends.Known, any Error>? {
        await lookBack(mayRun: mayRun, from: load) { try Trends.known($0, signal, on: day, now: now) }
    }

    /// Which suggestions the app could have made on their own day, for one page. Nil as in `known`.
    public func timings(of days: [LocalDay], _ rule: SuggestionRule, now: Date, mayRun: Bool,
                        from load: @escaping @Sendable () async throws -> RecordHistory?) async -> Result<[SuggestionCount.Timing], any Error>? {
        await lookBack(mayRun: mayRun, from: load) { history in
            try days.map { try SuggestionCount.timing(of: $0, rule, in: history, now: now) }
        }
    }

    private func lookBack<Answer: Sendable>(mayRun: Bool, from load: @escaping @Sendable () async throws -> RecordHistory?,
                                            _ make: @escaping @Sendable (RecordHistory) throws -> Answer) async -> Result<Answer, any Error>? {
        guard mayRun, !isOnHold else { wasReplayStopped = true; return nil }
        let mine = revision
        replay?.cancel()
        let work = Task.detached(priority: .userInitiated) { () throws -> Answer in
            guard let history = try await load() else { throw DailyValues.NotReady.beforeTheRecord }
            try Task.checkCancellation()
            return try make(history)
        }
        replays += 1
        let number = replays
        replay = Replay(cancel: { work.cancel() })
        let result = await withTaskCancellationHandler { await work.result } onCancel: { work.cancel() }
        if replays == number { replay = nil }
        // Stopped by `cancel`, which has noted it, or nobody waits for this one any more.
        guard mine == revision, !work.isCancelled else { return nil }
        if case .failure(is CancellationError) = result { wasReplayStopped = true; return nil }
        return result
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
