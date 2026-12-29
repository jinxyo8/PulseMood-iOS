import Foundation
import Observation

/// Runs one piece of work at a time, and only while the app is active and the iPhone is unlocked.
/// Losing either cancels the work. What it then does with the cancellation is its own business.
@MainActor @Observable
public final class ForegroundTask {
    public private(set) var isActive = false
    public private(set) var isUnlocked = true
    private var task: Task<Void, Never>?

    public init() {}

    public var mayRun: Bool { isActive && isUnlocked }
    public var isRunning: Bool { task != nil }

    public func update(isActive: Bool? = nil, isUnlocked: Bool? = nil) {
        if let isActive { self.isActive = isActive }
        if let isUnlocked { self.isUnlocked = isUnlocked }
        if !mayRun { cancel() }
    }

    public func cancel() { task?.cancel() }

    public func waitUntilDone() async { await task?.value }

    /// Does nothing if it may not run or is already running. Returns when the work is done.
    public func run(_ work: @escaping @MainActor () async -> Void) async {
        guard mayRun else { return }
        if let running = task {
            // Coming back while the work that leaving the app stopped is still winding down.
            guard running.isCancelled else { return }
            await running.value
            guard task == running || task == nil, mayRun else { return }
        }
        let new = Task { await work() }
        task = new
        await new.value
        if task == new { task = nil }
    }
}
