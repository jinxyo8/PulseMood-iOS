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

    /// What looking at the last message of the iPhone led to.
    public enum Check: Hashable, Sendable {
        /// Not looked yet.
        case starting
        case message(Data)
        /// Connected, but there was none.
        case noMessage
        case failed
    }

    /// Never a deletion.
    public private(set) var snapshot: RecoverySnapshot?
    /// It comes from the disk, and no message has confirmed it since. It isn't shown then: a newer deletion may not have been saved.
    private var isUnconfirmed = false
    /// Nil until it could be read. Before that nothing is shown and nothing is taken.
    private var place: Place?
    /// Its file was damaged, so it isn't known what was the newest. Only the last message, as the system keeps it, can say that.
    private var isPlaceLost = false
    /// Writing it failed. Tried again whenever the app is looked at.
    private var isPlaceUnsaved = false
    private var check = Check.starting
    /// The newest that arrived before it could be taken, and whether something unreadable came after it.
    private var held: (order: RecoverySnapshot.Order, data: Data)?
    private var heldUnreadable: Data?
    private let file: any TodayFile
    private let placeFile: any TodayFile

    public init(file: any TodayFile, place: any TodayFile) { (self.file, placeFile) = (file, place) }

    /// At the start, and again whenever the app is looked at: files may have been out of reach.
    public func open(now: Date) {
        if place == nil {
            do {
                if let data = try placeFile.load() {
                    let saved = try? JSONDecoder().decode(Place.self, from: data)
                    (place, isPlaceLost) = (saved ?? Place(), saved == nil)
                } else {
                    place = Place()
                }
            } catch { return }
        }
        if isPlaceUnsaved, let place { save(place) }
        if snapshot == nil, let place {
            if !place.hasContent || place.needsUpdate {
                // It should be gone already.
                removeFile()
            } else if let data = try? file.load() {
                // Only if it is the one that belongs to the newest message.
                if let saved = try? RecoverySnapshot.decode(data), saved.order == place.order { (snapshot, isUnconfirmed) = (saved, true) } else { removeFile() }
            }
        }
        takeHeld(now: now)
        expire(now: now)
    }

    /// Once connected, or when that failed.
    public func reconcile(_ found: Check, now: Date) {
        if place == nil { open(now: now) }
        check = found
        if case .message(let data) = found {
            // The system hands over its newest, so this may set the order anew. Nothing else may.
            if (try? JSONDecoder().decode(WatchMessage.self, from: data)) != nil { (isPlaceLost, heldUnreadable) = (false, nil) }
            take(data, now: now)
        }
        takeHeld(now: now)
        expire(now: now)
    }

    /// The connection takes too long. The page says so, until something comes after all.
    public func stopWaiting(now: Date) { if check == .starting { reconcile(.failed, now: now) } }

    /// Whether the order of a message can be judged.
    private var canTake: Bool { place != nil && !isPlaceLost }

    private func takeHeld(now: Date) {
        guard canTake else { return }
        let waiting = [held?.data, heldUnreadable].compactMap(\.self)
        (held, heldUnreadable) = (nil, nil)
        for data in waiting { take(data, now: now) }
    }

    /// Returns whether anything changed, so that the watch face is only asked to draw again then.
    @discardableResult public func take(_ data: Data, now: Date) -> Bool {
        if place == nil { open(now: now) }
        let message = try? JSONDecoder().decode(WatchMessage.self, from: data)
        guard canTake, let place else {
            if let message {
                if held.map({ $0.order < message.order }) ?? true { (held, heldUnreadable) = ((message.order, data), nil) }
            } else {
                heldUnreadable = data
            }
            return false
        }
        guard let message else {
            // Not even its order is known. What is here may be wrong by now, so it goes.
            guard !place.needsUpdate else { return false }
            keep(nil, Place(order: place.order, hasContent: false, needsUpdate: true))
            return true
        }
        if message.order == place.order, snapshot != nil {
            defer { isUnconfirmed = false }
            return isUnconfirmed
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
        /// It couldn't be found out what the newest is.
        case unchecked
        case needsUpdate
    }

    public func page(at now: Date, in zone: TimeZone) -> Page {
        if check == .starting { return .starting }
        guard let place, !isPlaceLost else { return .unchecked }
        if place.needsUpdate { return .needsUpdate }
        // `expire` may not have run yet.
        if let snapshot, snapshot.isOver(at: now) { return .nothing }
        guard let snapshot, !isUnconfirmed else { return snapshot != nil || place.hasContent || check == .failed ? .unchecked : .nothing }
        if snapshot.kind == .result { return .result(snapshot) }
        // Tomorrow there may be one that the iPhone hasn't looked for yet.
        return LocalDay(snapshot.madeAt, in: zone) == LocalDay(now, in: zone) ? .noNewNight(snapshot) : .nothing
    }

    /// The place first: from then on, nothing older on the disk is opened, also if it can't be replaced or deleted.
    private func keep(_ next: RecoverySnapshot?, _ place: Place) {
        (snapshot, isUnconfirmed, self.place, isPlaceLost) = (next, false, place, false)
        // Something has arrived, so there is a connection after all.
        if check == .failed { check = .noMessage }
        save(place)
        if let next, let data = try? next.encoded(), (try? file.save(data)) != nil { return }
        removeFile()
    }

    private func save(_ place: Place) {
        do {
            try placeFile.save(JSONEncoder().encode(place))
            isPlaceUnsaved = false
        } catch { isPlaceUnsaved = true }
    }

    private func removeFile() {
        // Without its content it can't be opened either.
        do { try file.delete() } catch { try? file.save(Data()) }
    }
}

extension RecoverySnapshot {
    /// Past its deadline: noon for a result, 48 hours for "no new night". Also when the clock was set back to before it was made.
    func isOver(at now: Date) -> Bool {
        kind == .result ? phase(at: now) == .nothingNew : now >= expiresAt || now <= madeAt.addingTimeInterval(-3600)
    }
}
