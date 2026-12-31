import Foundation

/// The small character, drawn on a 200 x 200 canvas with y pointing down. Foundation only, so the shapes are tested without a Mac.
/// Which result gets which look: docs/algorithms/character-and-tone.md.
public enum PulseBlob {
    public enum Look: String, CaseIterable, Sendable {
        case good, calm, resting, neutral
        /// The body of `calm` in gray without eyes: nothing about the user.
        case blank

        public var hasEyes: Bool { self != .blank }
        /// The narrow eyes of `neutral` don't blink.
        var blinks: Bool { hasEyes && self != .neutral }
        /// Seconds for one swell, and how strong it is. Animation only, it stands for no measurement.
        var breath: (period: Double, strength: Double) {
            switch self {
            case .good: (5, 1.1)
            case .calm: (5.2, 1)
            case .resting: (6.6, 0.8)
            case .neutral, .blank: (6, 0)
            }
        }

        /// Light grounds need the deeper colours.
        public func tint(onDark: Bool) -> Tint {
            switch self {
            case .good: Tint(onDark ? 0x38C995 : 0x2EA57A)
            case .calm: Tint(onDark ? 0x72ACF5 : 0x6496D6)
            case .resting: Tint(onDark ? 0xA595DC : 0x998ACC)
            case .neutral, .blank: Tint(onDark ? 0x939DA8 : 0x8A949E)
            }
        }

        var body: Body {
            switch self {
            case .good: Body(h2: 0.03, h3: 0.03, bump: 0.21, sx: 1.02, sy: 1.09, sag: -0.03, flat: 0, cy: 100)
            case .calm, .blank: Body(h2: 0.03, h3: 0.045, bump: 0.17, sx: 1.04, sy: 0.95, sag: 0.10, flat: 0.10, cy: 106)
            case .resting: Body(h2: 0.03, h3: 0.02, bump: 0.15, sx: 1.10, sy: 0.76, sag: 0.26, flat: 0.26, cy: 126)
            case .neutral: Body(h2: 0.015, h3: 0.015, bump: 0.11, sx: 0.86, sy: 0.82, sag: 0.04, flat: 0.04, cy: 104)
            }
        }

        var eye: Eye {
            switch self {
            case .good: Eye(a: 12, b: 15.5, y: -3)
            case .calm, .blank: Eye(a: 9, b: 17)
            case .resting: Eye(a: 13, b: 12.5, lid: 1, slope: 0.08, y: 6)
            case .neutral: Eye(a: 12, b: 5, y: 2)
            }
        }
    }

    public struct Tint: Hashable, Sendable {
        public var red, green, blue: Double

        init(_ hex: UInt32) {
            (red, green, blue) = (Double(hex >> 16 & 0xFF) / 255, Double(hex >> 8 & 0xFF) / 255, Double(hex & 0xFF) / 255)
        }
    }

    struct Body {
        var h2, h3: Double // Soft lopsidedness.
        var bump: Double // The pulse at the upper right, in every look.
        var sx, sy: Double
        var sag, flat: Double // Weight low in the body, and a flattened base.
        var cy: Double
    }

    struct Eye {
        var a, b: Double // Half the width and height.
        var lid = -30.0 // Height of the eyelid. -30 is fully open.
        var slope = 0.0 // The eyelid is lower toward the outside.
        var y = 0.0
    }

    public enum Part: Sendable { case body, leftEye, rightEye }

    /// One moment of the character.
    public struct Pose: Sendable {
        /// The weights add up to 1.
        var mix: [Look: Double]
        /// -1 to 1, with the strength of the look already in it.
        var breath = 0.0
        /// The spring after a tap, about -0.1 to 0.1.
        var squash = 0.0
        /// 1 is open, 0.12 the middle of a blink.
        var eyeOpen = 1.0

        public static func still(_ look: Look) -> Pose { Pose(mix: [look: 1]) }
    }

    /// A point of the outline. Its handles are (x - dx, y - dy) and (x + dx, y + dy).
    public struct Node: Sendable { public var x, y, dx, dy: Double }

    public static let canvas = 200.0
    private static let radius = 70.0, centreX = 97.0, eyeGap = 23.0, eyeLineX = 99.0, eyeLineY = -4.0

    /// The smooth closed outline. The body has 32 nodes and each eye 20 in every look, so that looks can blend.
    public static func nodes(_ part: Part, _ pose: Pose) -> [Node] {
        let n = part == .body ? 32 : 20, step = 2 * Double.pi / Double(n), h = 1e-4
        return (0..<n).map { i in
            let t = Double(i) * step
            let c = point(part, pose, t), a = point(part, pose, t - h), b = point(part, pose, t + h)
            return Node(x: c.x, y: c.y, dx: (b.x - a.x) / (2 * h) * step / 3, dy: (b.y - a.y) / (2 * h) * step / 3)
        }
    }

    private static func point(_ part: Part, _ pose: Pose, _ t: Double) -> (x: Double, y: Double) {
        var x = 0.0, y = 0.0
        for (look, weight) in pose.mix where weight > 0.001 {
            var p = look.body
            let q: (x: Double, y: Double)
            switch part {
            case .body:
                p.bump *= 1 + 0.16 * pose.breath
                p.sx *= (1 + 0.012 * pose.breath) * (1 + pose.squash)
                p.sy *= (1 + 0.022 * pose.breath) * (1 - pose.squash)
                q = bodyPoint(p, t)
            case .leftEye, .rightEye:
                let side = part == .leftEye ? -1.0 : 1.0, e = look.eye, k = eyePoint(e, t)
                q = (eyeLineX + side * (eyeGap + k.x), p.cy + eyeLineY + e.y + k.y * pose.eyeOpen)
            }
            x += q.x * weight
            y += q.y * weight
        }
        return (x, y)
    }

    private static func bodyPoint(_ p: Body, _ t: Double) -> (x: Double, y: Double) {
        func rad(_ degrees: Double) -> Double { degrees * .pi / 180 }
        let at = rad(-47), w = rad(17)
        let off = (t - at + 3 * .pi).truncatingRemainder(dividingBy: 2 * .pi) - .pi
        let r = 1 + p.h2 * cos(2 * (t - rad(155))) + p.h3 * cos(3 * (t - rad(150))) + p.bump * exp(-(off * off) / (2 * w * w))
        var x = radius * p.sx * r * cos(t), y = radius * p.sy * r * sin(t)
        x *= 1 + p.sag * (y / radius)
        if y > 0 { y -= p.flat * y * y / radius }
        return (centreX + x, p.cy + y)
    }

    /// The right eye, around its own middle. The left one mirrors it.
    private static func eyePoint(_ e: Eye, _ t: Double) -> (x: Double, y: Double) {
        let (x, y) = capsule(e.a, e.b, t), lid = e.lid + e.slope * x
        return (x, lid + 2 * log1p(exp((y - lid) / 2)))
    }

    /// An evenly spaced walk round a capsule, clockwise on screen from the middle of its right side.
    private static func capsule(_ a: Double, _ b: Double, _ t: Double) -> (x: Double, y: Double) {
        let m = min(a, b), h = a - m, v = b - m, q = m * .pi / 2
        var turn = (t / (2 * .pi)).truncatingRemainder(dividingBy: 1)
        if turn < 0 { turn += 1 }
        var s = turn * 4 * (h + v + q)
        func arc(_ cx: Double, _ cy: Double, _ from: Double) -> (x: Double, y: Double) { (cx + m * cos(from + s / m), cy + m * sin(from + s / m)) }
        if s < v { return (a, s) }
        s -= v
        if s < q { return arc(h, v, 0) }
        s -= q
        if s < 2 * h { return (h - s, b) }
        s -= 2 * h
        if s < q { return arc(-h, v, .pi / 2) }
        s -= q
        if s < 2 * v { return (-a, v - s) }
        s -= 2 * v
        if s < q { return arc(-h, -v, .pi) }
        s -= q
        if s < 2 * h { return (-h + s, -b) }
        s -= 2 * h
        if s < q { return arc(h, -v, .pi * 1.5) }
        s -= q
        return (a, s - v)
    }
}

/// The pose at any moment. It starts from the still drawing, and nothing jumps when a change is interrupted.
public struct PulseBlobMotion: Sendable {
    private static let change = 1.5, recolor = 0.7, blink = 0.2, blinkEvery = 4.3

    public private(set) var look: PulseBlob.Look
    private let beganAt: Date
    private var changedAt: Date
    private var fromMix: [PulseBlob.Look: Double], fromColors: [PulseBlob.Look: Double]
    private var fromPhase = 0.0, fromStrength: Double
    private var tappedAt: Date?

    public init(_ look: PulseBlob.Look, at now: Date) {
        (self.look, beganAt, changedAt) = (look, now, now)
        (fromMix, fromColors, fromStrength) = ([look: 1], [look: 1], look.breath.strength)
    }

    public mutating func change(to next: PulseBlob.Look, at now: Date) {
        guard next != look else { return }
        (fromMix, fromColors) = (weights(fromMix, now, Self.change), weights(fromColors, now, Self.recolor))
        (fromPhase, fromStrength) = (phase(now), strength(now))
        (look, changedAt) = (next, now)
    }

    public mutating func tap(at now: Date) { tappedAt = now }

    public func pose(at now: Date) -> PulseBlob.Pose {
        var pose = PulseBlob.Pose(mix: weights(fromMix, now, Self.change))
        pose.breath = sin(phase(now)) * strength(now)
        if let tappedAt {
            let q = now.timeIntervalSince(tappedAt)
            if q >= 0, q < 1.4 { pose.squash = exp(-4.2 * q) * sin(15 * q) * 0.13 }
        }
        if look.blinks {
            // One blink at an uneven moment in each stretch of time.
            let t = max(0, now.timeIntervalSince(beganAt)), slot = (t / Self.blinkEvery).rounded(.down)
            let noise = abs(sin((slot + 1) * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1)
            let z = t - slot * Self.blinkEvery - 0.4 - noise * 3.4
            if z > 0, z < Self.blink { pose.eyeOpen = max(0.12, abs(z / (Self.blink / 2) - 1)) }
        }
        return pose
    }

    public func tint(at now: Date, onDark: Bool) -> PulseBlob.Tint {
        var mixed = PulseBlob.Tint(0)
        for (look, weight) in weights(fromColors, now, Self.recolor) {
            let tint = look.tint(onDark: onDark)
            mixed.red += tint.red * weight
            mixed.green += tint.green * weight
            mixed.blue += tint.blue * weight
        }
        return mixed
    }

    private func progress(_ now: Date, _ seconds: Double) -> Double {
        let k = min(1, max(0, now.timeIntervalSince(changedAt) / seconds))
        return k * k * (3 - 2 * k)
    }

    private func weights(_ from: [PulseBlob.Look: Double], _ now: Date, _ seconds: Double) -> [PulseBlob.Look: Double] {
        let k = progress(now, seconds)
        var mix = from.mapValues { $0 * (1 - k) }
        mix[look, default: 0] += k
        return mix
    }

    private func phase(_ now: Date) -> Double { fromPhase + max(0, now.timeIntervalSince(changedAt)) / look.breath.period * 2 * .pi }
    private func strength(_ now: Date) -> Double { fromStrength + (look.breath.strength - fromStrength) * progress(now, Self.change) }
}
