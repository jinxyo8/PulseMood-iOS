import Foundation
import Observation

extension RecoverySnapshot {
    /// Its place among all others. After everything was deleted, a new record begins and nothing older counts.
    public struct Order: Codable, Hashable, Comparable, Sendable {
        public var record: Int
        public var number: Int
        public static func < (a: Order, b: Order) -> Bool { (a.record, a.number) < (b.record, b.number) }
    }

    public var order: Order { Order(record: record, number: number) }
}

/// What travels from the iPhone to the Watch. These four fields never change, so that an older Watch app still
/// knows the order of something it can't read.
public struct WatchMessage: Codable, Hashable, Sendable {
    /// Under which name it travels.
    public static let key = "message"

    public let record: Int
    public let number: Int
    /// Of the content.
    public let schema: Int
    /// Nil takes away what is there.
    public let content: Data?

    var order: RecoverySnapshot.Order { .init(record: record, number: number) }

    public init(_ snapshot: RecoverySnapshot) throws {
        (record, number, schema) = (snapshot.record, snapshot.number, snapshot.schema)
        content = try snapshot.kind == .cleared ? nil : snapshot.encoded()
    }

    init(clearing order: RecoverySnapshot.Order) {
        (record, number, schema, content) = (order.record, order.number, RecoverySnapshot.schema, nil)
    }
}

/// The Watch that is active now. An iPhone can have several, one at a time.
@MainActor public protocol WatchChannel: AnyObject {
    /// False without a connection to the system's service, a Watch, or the app on it.
    var isReady: Bool { get }
    /// Kept for each Watch, and gone with the app on it.
    func loadState() throws -> WatchSender.WatchState?
    func save(_ state: WatchSender.WatchState) throws
    /// Replaces whatever is still waiting for this Watch.
    func deliver(_ message: Data) throws
}

/// Decides what the iPhone sends to the Watch. Nothing goes there before the user turns it on.
@MainActor @Observable
public final class WatchSender {
    public struct Settings: Codable, Hashable, Sendable {
        public var isOn = false
        /// The newest deletion. Every Watch that may hold something older gets it, also after a restart.
        var clear: RecoverySnapshot.Order?
        /// Until then some Watch may still hold something. After that it has gone by itself.
        var holdsUntil: Date?

        public init() {}
    }

    /// About one Watch. It says nothing about the user.
    public struct WatchState: Codable, Hashable, Sendable {
        /// Set before a result is handed over, and unset after a deletion was.
        var mayHold = false
        /// The newest that the system has taken.
        var handed: RecoverySnapshot.Order?
    }

    public private(set) var settings: Settings { didSet { if settings != oldValue { keep(settings) } } }
    public var isOn: Bool { settings.isOn }
    /// A deletion hasn't been handed over to the active Watch, or there is none now.
    public private(set) var isClearing = false
    /// The user's own result, while it is turned on.
    private var latest: RecoverySnapshot?
    private let keep: (Settings) -> Void
    private let channel: any WatchChannel

    public init(_ settings: Settings, channel: any WatchChannel, keep: @escaping (Settings) -> Void) {
        (self.settings, self.channel, self.keep) = (settings, channel, keep)
    }

    /// Whether there is anything to send or take away. Otherwise no connection is needed.
    public func isNeeded(now: Date) -> Bool { isOn || settings.holdsUntil.map { now < $0 } == true }

    /// `current` is the user's own result, never sample data, and newer than the last deletion.
    public func turnOn(sending current: RecoverySnapshot?, now: Date) {
        settings.isOn = true
        if let current { offer(current, now: now) }
    }

    /// `cleared` is newer than everything sent before.
    public func turnOff(_ cleared: RecoverySnapshot, now: Date) {
        settings.isOn = false
        offer(cleared, now: now)
    }

    /// Every change of the result, and every time it is thrown away.
    public func offer(_ next: RecoverySnapshot, now: Date) {
        if next.kind == .cleared {
            latest = nil
            // Stored before it is sent, so that a restart in between can't forget it.
            if isNeeded(now: now), settings.clear.map({ $0 < next.order }) ?? true { settings.clear = next.order }
        } else if isOn, latest.map({ $0.order < next.order }) ?? true {
            latest = next
        }
        reconcile(now: now)
    }

    /// Whenever the connection is ready, or another Watch became active. Sends only what this Watch doesn't have yet.
    public func reconcile(current: RecoverySnapshot? = nil, now: Date) {
        if isOn, let current, current.kind != .cleared, latest.map({ $0.order < current.order }) ?? true { latest = current }
        // What some Watch may still hold goes by itself later than this.
        guard isNeeded(now: now) else { isClearing = false; return }
        guard channel.isReady else { isClearing = !isOn; return }
        // If it can't be told, this Watch may hold anything.
        var state: WatchState
        do { state = try channel.loadState() ?? WatchState() } catch { state = WatchState(mayHold: true) }
        func isNew(_ order: RecoverySnapshot.Order) -> Bool { state.handed.map { $0 < order } ?? true }

        if isOn, let latest, settings.clear.map({ $0 < latest.order }) ?? true {
            isClearing = false
            guard isNew(latest.order), let message = try? JSONEncoder().encode(WatchMessage(latest)) else { return }
            state.mayHold = true
            settings.holdsUntil = max(settings.holdsUntil ?? latest.expiresAt, latest.expiresAt)
            // Without this note it couldn't be taken away again, so then it isn't sent.
            guard (try? channel.save(state)) != nil, (try? channel.deliver(message)) != nil else { return }
            state.handed = latest.order
            try? channel.save(state)
        } else if let clear = settings.clear, state.mayHold {
            isClearing = true
            guard isNew(clear) else { isClearing = false; return }
            guard let message = try? JSONEncoder().encode(WatchMessage(clearing: clear)), (try? channel.deliver(message)) != nil else { return }
            (state.mayHold, state.handed, isClearing) = (false, clear, false)
            // If this fails, it is sent once more. That does no harm.
            try? channel.save(state)
        } else {
            isClearing = false
        }
    }
}

/// What the Watch keeps: the newest result, and apart from it the place of the newest message, also of a deletion.
/// So something older that arrives late never comes back, whatever could be saved.
@MainActor @Observable
public final class WatchKeeper {
    /// Says nothing about the user, and stays readable while the Watch is locked.
    struct Place: Codable, Hashable, Sendable {
        var order: RecoverySnapshot.Order?
        /// The newest message had content. If that isn't here, the same message may bring it again.
        var hasContent = false
        /// The iPhone has a newer version of PulseMood, and what it sent can't be read here.
        var needsUpdate = false
    }

    /// Never a deletion.
    public private(set) var snapshot: RecoverySnapshot?
    /// Nil until it could be read. Before that nothing is shown and nothing is taken.
    private var place: Place?
    /// The last message of the iPhone has been looked at since the start. What was saved isn't shown before.
    private var isReconciled = false
    /// Arrived before the place could be read.
    private var held: Data?
    private let file: any TodayFile
    private let placeFile: any TodayFile

    public init(file: any TodayFile, place: any TodayFile) { (self.file, placeFile) = (file, place) }

    /// At the start, and again whenever the app is looked at: files may have been out of reach.
    public func open(now: Date) {
        if place == nil {
            do {
                // One that is damaged says nothing. Then what was saved can't be trusted either.
                place = try placeFile.load().map { (try? JSONDecoder().decode(Place.self, from: $0)) ?? Place() } ?? Place()
            } catch { return }
        }
        if snapshot == nil, let place {
            if !place.hasContent || place.needsUpdate {
                // It should be gone already.
                try? file.delete()
            } else if let data = try? file.load() {
                // Only if it is the one that belongs to the newest message.
                if let saved = try? RecoverySnapshot.decode(data), saved.order == place.order { snapshot = saved } else { try? file.delete() }
            }
        }
        if let held {
            self.held = nil
            take(held, now: now)
        }
        expire(now: now)
    }

    /// Once connected, with the last message of the iPhone, or nil if there never was one.
    public func reconcile(with message: Data?, now: Date) {
        if let message { take(message, now: now) }
        isReconciled = true
        expire(now: now)
    }

    /// Returns whether anything changed, so that the watch face is only asked to draw again then.
    @discardableResult public func take(_ data: Data, now: Date) -> Bool {
        if place == nil { open(now: now) }
        guard let place else { held = data; return false }
        guard let message = try? JSONDecoder().decode(WatchMessage.self, from: data) else {
            // Not even its order is known. What is here may be wrong by now, so it goes.
            guard !place.needsUpdate else { return false }
            keep(nil, Place(order: place.order, hasContent: false, needsUpdate: true))
            return true
        }
        // The same message again counts only if its content was lost here, or couldn't be read before an update.
        let isMissing = place.hasContent && snapshot == nil && message.order == place.order
        guard place.order.map({ $0 < message.order }) ?? true || isMissing else { return false }
        guard let content = message.content else {
            keep(nil, Place(order: message.order))
            return true
        }
        guard message.schema <= RecoverySnapshot.schema, let next = try? RecoverySnapshot.decode(content), next.order == message.order, next.kind != .cleared else {
            guard !(isMissing && place.needsUpdate) else { return false }
            keep(nil, Place(order: message.order, hasContent: true, needsUpdate: true))
            return true
        }
        keep(next, Place(order: message.order, hasContent: true))
        expire(now: now)
        return true
    }

    /// The first moment after its deadline at which the app runs. Everything goes except its place in the order.
    public func expire(now: Date) {
        guard let snapshot, let place, snapshot.isOver(at: now) else { return }
        keep(nil, Place(order: place.order))
    }

    /// What the Watch app shows.
    public enum Page: Hashable, Sendable {
        /// For a moment, until the last message has been looked at.
        case starting
        case result(RecoverySnapshot)
        /// The iPhone looked today and found none.
        case noNewNight(RecoverySnapshot)
        /// Never turned on, turned off, deleted or too old. Which of these isn't known here, so it isn't guessed.
        case nothing
        case needsUpdate
    }

    public func page(at now: Date, in zone: TimeZone) -> Page {
        guard isReconciled else { return .starting }
        if place?.needsUpdate == true { return .needsUpdate }
        guard let snapshot, !snapshot.isOver(at: now) else { return .nothing }
        if snapshot.kind == .result { return .result(snapshot) }
        // Tomorrow there may be one that the iPhone hasn't looked for yet.
        return LocalDay(snapshot.madeAt, in: zone) == LocalDay(now, in: zone) ? .noNewNight(snapshot) : .nothing
    }

    /// The place first: from then on, nothing older on the disk is opened, also if it can't be replaced or deleted.
    private func keep(_ next: RecoverySnapshot?, _ place: Place) {
        (snapshot, self.place) = (next, place)
        if let data = try? JSONEncoder().encode(place) { try? placeFile.save(data) }
        guard let next, (try? file.save(next.encoded())) != nil else {
            try? file.delete()
            return
        }
    }
}

extension RecoverySnapshot {
    /// Past its deadline: noon for a result, 48 hours for "no new night". Also when the clock was set back to before it was made.
    func isOver(at now: Date) -> Bool {
        kind == .result ? phase(at: now) == .nothingNew : now >= expiresAt || now <= madeAt.addingTimeInterval(-3600)
    }
}
