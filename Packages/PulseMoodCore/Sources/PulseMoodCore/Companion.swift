import Foundation

/// What the small character shows. It repeats the result and never says more than it.
/// Rules: docs/algorithms/character-and-tone.md.
public struct Companion: Hashable, Sendable {
    public enum Mood: String, CaseIterable, Sendable {
        case doingWell, calm, resting
        /// Something can't be said clearly. Never worried.
        case attentive
        /// No new night yet.
        case waiting
        /// Nothing about the user: turned off, deleted, or never started.
        case generic

        /// `neutral` stands in for both: the words beside it say which.
        public var look: PulseBlob.Look {
            switch self {
            case .doingWell: .good
            case .calm: .calm
            case .resting: .resting
            case .attentive, .waiting: .neutral
            case .generic: .blank
            }
        }
    }

    public let mood: Mood
    /// Last night, and calculated since the app opened. Anything else comes with its date and stands still.
    public let isFresh: Bool

    public static func mood(_ state: OvernightRecovery.State) -> Mood {
        switch state {
        case .more: .doingWell
        case .usual: .calm
        case .less: .resting
        case .oneSignal, .disagree, .notEnoughData: .attentive
        }
    }

    /// `isEarlier`: saved before, and not calculated again yet.
    public init(_ snapshot: RecoverySnapshot?, isEarlier: Bool = false, now: Date) {
        guard let snapshot, snapshot.kind != .cleared else { (mood, isFresh) = (.generic, false); return }
        let phase = snapshot.phase(at: now)
        guard phase != .nothingNew, let state = snapshot.state else { (mood, isFresh) = (.waiting, false); return }
        (mood, isFresh) = (Self.mood(state), phase == .lastNight && !isEarlier)
    }

    /// Where and how it is on screen.
    public struct Conditions: Hashable, Sendable {
        public var isVisible: Bool
        /// False while the app is away, and on a dimmed Watch.
        public var isActive: Bool
        public var isLowPower: Bool
        public var reducesMotion: Bool
        public var isOnWatchFace: Bool

        public init(isVisible: Bool, isActive: Bool, isLowPower: Bool, reducesMotion: Bool, isOnWatchFace: Bool = false) {
            (self.isVisible, self.isActive, self.isLowPower, self.reducesMotion, self.isOnWatchFace) = (isVisible, isActive, isLowPower, reducesMotion, isOnWatchFace)
        }
    }

    /// Only for a new result: an older one stands still beside its date, and so does waiting.
    public func moves(_ c: Conditions) -> Bool { isFresh && c.isVisible && c.isActive && !c.isLowPower && !c.reducesMotion && !c.isOnWatchFace }
}

/// How the one line below the result is said. It changes nothing else: not the result, its reasons or its time.
public enum Tone: String, CaseIterable, Codable, Sendable {
    case plain, gentle, playful

    public func name(_ language: ReportLanguage) -> String {
        switch (self, language) {
        case (.plain, .english): "Plain"
        case (.gentle, .english): "Gentle"
        case (.playful, .english): "Playful"
        case (.plain, .chinese): "简洁"
        case (.gentle, .chinese): "温和"
        case (.playful, .chinese): "轻松"
        }
    }

    /// The same for every result, so that it can't praise or worry.
    public func line(_ language: ReportLanguage) -> String {
        switch (self, language) {
        case (.plain, .english): "Your overnight readings are ready."
        case (.gentle, .english): "Take a moment to see how you feel."
        case (.playful, .english): "A little morning check-in."
        case (.plain, .chinese): "昨晚的数据已经准备好。"
        case (.gentle, .chinese): "花一点时间，感受一下自己现在怎么样。"
        case (.playful, .chinese): "早上来打个招呼。"
        }
    }

    /// Nil unless last night's result is new: beside an older one the line would make it look fresh.
    /// Nil too without enough data, because nothing is ready then.
    public func line(for snapshot: RecoverySnapshot, isEarlier: Bool, now: Date, _ language: ReportLanguage) -> String? {
        Companion(snapshot, isEarlier: isEarlier, now: now).isFresh && snapshot.state != .notEnoughData ? line(language) : nil
    }
}
