import Foundation
@testable import PulseMoodCore
import Testing

@MainActor @Suite struct BreathingTests {
    private let pace = BreathingPace()

    @Test func oneMinuteInSixRounds() throws {
        #expect(pace.length == 60)
        #expect(pace.moment(at: -0.1) == nil && pace.moment(at: 60) == nil)
        let first = try #require(pace.moment(at: 0)), last = try #require(pace.moment(at: 59.9))
        #expect(first.round == 1 && first.phase == .breatheIn && first.progress == 0 && first.secondsLeft == 4 && first.openness == 0)
        #expect(last.round == 6 && last.phase == .breatheOut && last.secondsLeft == 1 && last.openness < 0.02)
        #expect(pace.moment(at: 4)?.phase == .breatheOut && pace.moment(at: 4)?.openness == 1 && pace.moment(at: 3.99)?.secondsLeft == 1)
        // Every change once, in order.
        let steps = stride(from: 0.0, to: 60, by: 0.05).compactMap { pace.moment(at: $0)?.step }
        #expect(steps == steps.sorted() && Set(steps) == Set(0..<12))
    }

    /// Looks at the clock that come late never move the end.
    @Test func delaysDontAddUp() {
        let s = BreathingSession()
        s.start(at: 100)
        var time = 100.0
        while s.isRunning { time += 0.73; s.tick(at: time) }
        #expect(s.state == .finished && time < 160.74)
    }

    @Test func stoppingIsAtOnceAndForGood() {
        let s = BreathingSession()
        #expect(s.start(at: 0) && !s.start(at: 5), "Only one at a time")
        s.tick(at: 1)
        s.stop()
        #expect(s.state == .stopped && s.moment(at: 1.1) == nil)
        s.tick(at: 2)
        #expect(s.state == .stopped)
        #expect(s.start(at: 10) && s.moment(at: 10)?.round == 1, "From the beginning")
    }

    @Test func doesntGoOnAfterAnInterruption() {
        for gap in [3.1, 30, 600] {
            let s = BreathingSession()
            s.start(at: 0)
            s.tick(at: 1)
            s.tick(at: 1 + gap)
            #expect(s.state == .stopped)
        }
    }

    @Test func isFollowedToItsEnd() async {
        let s = BreathingSession()
        var time = 0.0, steps: [Int?] = []
        s.start(at: 0)
        let isCompleted = await s.follow(clock: { time }, pause: { time += 0.5 }) { if steps.last != $0?.step { steps.append($0?.step) } }
        #expect(isCompleted)
        #expect(steps == Array(0..<12) + [nil])
        // Nothing runs any more.
        #expect(await !s.follow(clock: { time }, pause: {}) { _ in Issue.record() })
    }

    /// Stop and Start again, before the first one has noticed.
    @Test func anEndedExerciseLeavesTheNextOneAlone() async {
        let s = BreathingSession()
        var time = 0.0, first: [Int?] = [], second: [Int?] = []
        s.start(at: 0)
        let isFirstCompleted = await s.follow(clock: { time }, pause: {
            time += 0.5
            if time == 5 {
                s.stop()
                s.start(at: time)
            }
        }) { first.append($0?.step) }
        #expect(!isFirstCompleted)
        #expect(first.last == 1)
        #expect(!first.contains(nil))
        #expect(s.isRunning)
        let isSecondCompleted = await s.follow(clock: { time }, pause: { time += 0.5 }) { if second.last != $0?.step { second.append($0?.step) } }
        #expect(isSecondCompleted)
        #expect(second == Array(0..<12) + [nil])
        #expect(time == 65)
    }

    @Test func stoppingIsNoCompletion() async {
        let s = BreathingSession()
        var time = 0.0, last: BreathingPace.Moment?
        s.start(at: 0)
        #expect(await !s.follow(clock: { time }, pause: { time += 0.5; if time == 3 { s.stop() } }) { last = $0 })
        #expect(last == nil)
        #expect(s.state == .stopped)
    }
}
