import Foundation
import Observation

/// Where the last result is saved. The app uses a protected file that isn't backed up.
public protocol TodayFile: Sendable {
    func load() throws -> Data?
    func save(_ data: Data) throws
    func delete() throws
}

/// Holds the result Today shows, and saves it so that Today can open with it before the record has been read.
/// A saved result goes as soon as anything it was made from is gone or has changed.
@MainActor @Observable
public final class TodayKeeper {
    public private(set) var snapshot: RecoverySnapshot?
    /// It was made earlier, and nothing newer has been calculated since the app opened.
    public private(set) var isFromEarlier = false
    /// The last number used. It says nothing about the user and must survive a deletion.
    private var lastNumber: Int { didSet { keepNumber(lastNumber) } }
    /// Without one of these there can't be a result, or not the same one.
    public static let inputs = Set(OvernightRecovery.signals.flatMap(\.inputs))
    private let file: any TodayFile
    private let keepNumber: (Int) -> Void

    public init(file: any TodayFile, lastNumber: Int, keepNumber: @escaping (Int) -> Void) {
        (self.file, self.lastNumber, self.keepNumber) = (file, lastNumber, keepNumber)
    }

    /// At the start, unless a deletion is unfinished. What can't be used any more is deleted.
    public func open(now: Date) {
        // While the iPhone is locked it can't be read, which is no reason to delete it.
        guard snapshot == nil, let data = try? file.load() else { return }
        guard let saved = try? RecoverySnapshot.decode(data), saved.isUsable(at: now) else { _ = try? discard(); return }
        (snapshot, isFromEarlier) = (saved, true)
    }

    /// After every calculation, and when noon or midnight has passed. `record` is nil for sample data, which is never saved.
    public func update(_ trends: Trends, record: RecordInfo?, now: Date, zone: TimeZone) {
        let next = RecoverySnapshot(RecoveryNow(trends, now: now, zone: zone), record: record.map { Int($0.startedAt.timeIntervalSince1970) } ?? 0,
                                    number: RecoverySnapshot.number(after: lastNumber, now: now), healthReadAt: record?.lastSync, now: now)
        isFromEarlier = false
        if let snapshot, snapshot.saysTheSame(as: next) { return }
        // After a flight to the west it can be the day before that night again. Its own times still count.
        if let snapshot, snapshot.record == next.record, let night = snapshot.night, night > trends.today, snapshot.isUsable(at: now) { return }
        lastNumber = next.number
        snapshot = next
        guard record != nil else { return }
        // If it can't be saved, the next start calculates it. An older one must not stay in its place.
        do {
            if next.isUsable(at: now) { try file.save(next.encoded()) } else { try file.delete() }
        } catch {
            try? file.delete()
        }
    }

    /// Before anything it was made from is deleted, can't be used any more or changes. Throws if the saved one could
    /// still be opened later. Then the change must not be stored yet either.
    /// `keepingScreen` is for sample data, which has nothing to do with the saved one.
    public func discard(keepingScreen: Bool = false) throws {
        if !keepingScreen { leave() }
        do { try file.delete() } catch {
            // Without its content it can't be opened either.
            try file.save(Data())
        }
    }

    /// Takes it off the screen only, for changes between sample data and the user's own.
    public func leave() { (snapshot, isFromEarlier) = (nil, false) }

    /// Noon or midnight has passed, and there may be no trends to calculate it from.
    public func expire(now: Date) {
        if let snapshot, snapshot.kind == .result, !snapshot.isUsable(at: now) { try? discard() }
    }

    /// When Today needs other words, or none.
    public func nextChange(after now: Date, zone: TimeZone) -> Date {
        min(Recency.nextChange(after: now, in: zone), snapshot?.changes(after: now).first ?? .distantFuture)
    }
}

extension RecoverySnapshot {
    /// Apart from its number and the time it was made.
    func saysTheSame(as other: RecoverySnapshot) -> Bool {
        (record, kind, rules, night, state, certainty) == (other.record, other.kind, other.rules, other.night, other.state, other.certainty)
            && readings == other.readings && causes == other.causes && healthReadAt == other.healthReadAt
            && datedFrom == other.datedFrom && validUntil == other.validUntil
    }
}
