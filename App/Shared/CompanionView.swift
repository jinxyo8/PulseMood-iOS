import PulseMoodCore
import SwiftUI

/// The character beside a result. It repeats the words and never says more. Rules: docs/algorithms/character-and-tone.md.
struct CompanionView: View {
    let companion: Companion
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase
    /// The Watch with the wrist down.
    @Environment(\.isLuminanceReduced) private var isDimmed
    @State private var isVisible = false
    @State private var isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    /// Nil while it stands still.
    @State private var motion: PulseBlobMotion?

    var body: some View {
        let look = companion.mood.look, onDark = scheme == .dark
        let moves = companion.moves(.init(isVisible: isVisible, isActive: phase == .active && !isDimmed, isLowPower: isLowPower, reducesMotion: reducesMotion))
        Group {
            if moves, let motion {
                TimelineView(.animation(minimumInterval: 1 / 30)) { context in
                    PulseBlobMark(pose: motion.pose(at: context.date), tint: motion.tint(at: context.date, onDark: onDark), hasEyes: look.hasEyes)
                }
                .onTapGesture { self.motion?.tap(at: .now) }
            } else {
                PulseBlobMark(pose: .still(look), tint: look.tint(onDark: onDark), hasEyes: look.hasEyes)
            }
        }
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
        .onChange(of: moves, initial: true) { _, moves in motion = moves ? PulseBlobMotion(look, at: .now) : nil }
        .onChange(of: look) { _, look in motion?.change(to: look, at: .now) }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)) { _ in
            isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        // The words beside it carry the meaning.
        .accessibilityHidden(true)
    }
}

/// For the watch face, where nothing moves. Without its colour the eyes still tell the looks apart.
struct StillCompanion: View {
    let mood: Companion.Mood

    var body: some View {
        PulseBlobMark(pose: .still(mood.look), tint: mood.look.tint(onDark: true), hasEyes: mood.look.hasEyes).accessibilityHidden(true)
    }
}

/// One drawing. The eyes are cut out and show the ground behind.
private struct PulseBlobMark: View {
    let pose: PulseBlob.Pose
    let tint: PulseBlob.Tint
    let hasEyes: Bool

    var body: some View {
        ZStack {
            PulseBlobShape(part: .body, pose: pose).fill(Color(.sRGB, red: tint.red, green: tint.green, blue: tint.blue))
            if hasEyes {
                Group {
                    PulseBlobShape(part: .leftEye, pose: pose)
                    PulseBlobShape(part: .rightEye, pose: pose)
                }
                .blendMode(.destinationOut)
            }
        }
        .compositingGroup()
        .aspectRatio(1, contentMode: .fit)
    }
}

private struct PulseBlobShape: Shape {
    let part: PulseBlob.Part
    let pose: PulseBlob.Pose

    func path(in rect: CGRect) -> Path {
        let nodes = PulseBlob.nodes(part, pose), scale = min(rect.width, rect.height) / PulseBlob.canvas, half = PulseBlob.canvas / 2
        func place(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: rect.midX + (x - half) * scale, y: rect.midY + (y - half) * scale) }
        var path = Path()
        path.move(to: place(nodes[0].x, nodes[0].y))
        for (i, a) in nodes.enumerated() {
            let b = nodes[(i + 1) % nodes.count]
            path.addCurve(to: place(b.x, b.y), control1: place(a.x + a.dx, a.y + a.dy), control2: place(b.x - b.dx, b.y - b.dy))
        }
        path.closeSubpath()
        return path
    }
}
