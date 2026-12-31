import Foundation
import Testing
@testable import PulseMoodCore

struct PulseBlobTests {
    typealias Look = PulseBlob.Look
    typealias Points = [(node: Int, x: Double, y: Double)]

    /// Points of the drawings as they were approved.
    static let approved: [Look: [(PulseBlob.Part, Points)]] = [
        .good: [
            (.body, [(0, 170.105, 100), (4, 146.235, 153.857), (8, 97, 172.54), (12, 45.554, 156.337), (16, 24.223, 100), (20, 47.677, 48.432), (24, 97, 22.229), (28, 159.816, 34.701)]),
            (.leftEye, [(0, 64, 93), (5, 76, 108.5), (10, 88, 93), (15, 76, 77.501)]),
            (.rightEye, [(0, 134, 93), (5, 122, 108.5), (10, 110, 93), (15, 122, 77.501)]),
        ],
        .calm: [
            (.body, [(0, 171.475, 106), (4, 152.452, 150.223), (8, 97, 162.694), (12, 38.854, 152.085), (16, 22.796, 106), (20, 51.433, 61.554), (24, 97, 37.329), (28, 152.06, 51.454)]),
            (.leftEye, [(0, 67, 102), (5, 76, 119), (10, 85, 102), (15, 76, 85.003)]),
            (.rightEye, [(0, 131, 102), (5, 122, 119), (10, 113, 102), (15, 122, 85.003)]),
        ],
        .resting: [
            (.body, [(0, 175.738, 126), (4, 158.44, 158.122), (8, 97, 167.407), (12, 32.349, 159.361), (16, 18.515, 126), (20, 51.627, 89.778), (24, 97, 72.436), (28, 149.841, 82.446)]),
            (.leftEye, [(0, 63, 130.656), (5, 76, 140.506), (10, 89, 129.366), (15, 76, 129.002)]),
            (.rightEye, [(0, 135, 130.656), (5, 122, 140.506), (10, 109, 129.366), (15, 122, 129.002)]),
        ],
        .neutral: [
            (.body, [(0, 157.925, 104), (4, 140.516, 143.612), (8, 97, 158.194), (12, 52.46, 144.501), (16, 36.22, 104), (20, 56.317, 64.309), (24, 97, 46.035), (28, 143.039, 58.942)]),
            (.leftEye, [(0, 64, 102), (5, 76, 107), (10, 88, 102), (15, 76, 97)]),
            (.rightEye, [(0, 134, 102), (5, 122, 107), (10, 110, 102), (15, 122, 97)]),
        ],
    ]

    @Test func theShapesMatchTheApprovedDrawings() {
        for (look, parts) in Self.approved {
            for (part, points) in parts {
                let nodes = PulseBlob.nodes(part, .still(look))
                #expect(nodes.count == (part == .body ? 32 : 20))
                for p in points { #expect(abs(nodes[p.node].x - p.x) < 0.01 && abs(nodes[p.node].y - p.y) < 0.01, "\(look) \(part) \(p.node)") }
            }
        }
        #expect(Set(Self.approved.keys) == Set(Look.allCases.filter(\.hasEyes)))
    }

    /// Without a result it must not look like "about usual".
    @Test func nothingAboutTheUserLooksDifferentFromCalm() {
        #expect(Companion.Mood.generic.look == .blank)
        #expect(!Look.blank.hasEyes)
        for onDark in [true, false] { #expect(Look.blank.tint(onDark: onDark) != Look.calm.tint(onDark: onDark)) }
        #expect(Companion.Mood.allCases.filter { $0.look == .calm } == [.calm])
    }

    @Test func everythingStaysOnTheCanvas() {
        for look in Look.allCases {
            var motion = PulseBlobMotion(look, at: start)
            motion.tap(at: start.addingTimeInterval(1))
            for i in 0..<200 {
                for node in PulseBlob.nodes(.body, motion.pose(at: start.addingTimeInterval(Double(i) * 0.05))) {
                    #expect((0...200).contains(node.x) && (0...200).contains(node.y))
                }
            }
        }
    }

    @Test func itStartsFromTheStillDrawing() {
        for look in Look.allCases {
            let motion = PulseBlobMotion(look, at: start)
            #expect(distance(motion.pose(at: start), .still(look)) < 0.001)
            #expect(motion.tint(at: start, onDark: true) == look.tint(onDark: true))
        }
    }

    /// Also when the look changes again halfway. A blink and a tap are quick on purpose, so only the body counts here.
    @Test func nothingJumps() {
        var motion = PulseBlobMotion(.neutral, at: start), last = motion.pose(at: start), lastTint = motion.tint(at: start, onDark: false)
        for i in 1...300 {
            let now = start.addingTimeInterval(Double(i) / 30)
            if i == 60 { motion.change(to: .good, at: now) }
            if i == 80 { motion.change(to: .resting, at: now) }
            if i == 90 { motion.change(to: .good, at: now) }
            let pose = motion.pose(at: now), tint = motion.tint(at: now, onDark: false)
            #expect(distance(pose, last) < 2.5, "Frame \(i)")
            #expect(max(abs(tint.red - lastTint.red), abs(tint.green - lastTint.green), abs(tint.blue - lastTint.blue)) < 0.05, "Frame \(i)")
            (last, lastTint) = (pose, tint)
        }
        #expect(motion.look == .good)
        #expect(abs(motion.tint(at: start.addingTimeInterval(60), onDark: false).green - Look.good.tint(onDark: false).green) < 1e-9)
    }

    /// No breath and no blink that could be taken for a measurement.
    @Test func neutralAndBlankStandStillEvenInMotion() {
        for look in [Look.neutral, .blank] {
            let motion = PulseBlobMotion(look, at: start)
            for i in 0..<300 {
                let pose = motion.pose(at: start.addingTimeInterval(Double(i) / 30))
                #expect(pose.breath == 0 && pose.eyeOpen == 1)
            }
        }
    }

    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func distance(_ a: PulseBlob.Pose, _ b: PulseBlob.Pose) -> Double {
        zip(PulseBlob.nodes(.body, a), PulseBlob.nodes(.body, b)).map { max(abs($0.x - $1.x), abs($0.y - $1.y)) }.max()!
    }
}
