import Foundation
@testable import PulseMoodCore
import Testing

@Suite struct CompanionTests {
    private static let made = Assessments.madeUp((0...40).map { i in
        let x = Double(i * 7 % 30) / 10 - 1.5
        return MadeUpNight((hrv: exp(4 + x / 10), heartRate: 60 + 2 * x, sleep: 420 + 20 * x))
    }, days: 35...40)
    private let morning = Date(timeIntervalSince1970: 40 * 86_400 + 8 * 3600)

    /// A saved result that says something else, as if another night had been calculated.
    private func snapshot(_ state: OvernightRecovery.State) throws -> RecoverySnapshot {
        let now = RecoveryNow(Trends(Self.made, [], today: LocalDay(number: 40)), now: morning, zone: utc)
        let s = RecoverySnapshot(now, record: 1, number: 1, healthReadAt: morning, now: morning)
        var json = try #require(try JSONSerialization.jsonObject(with: s.encoded()) as? [String: Any])
        json["state"] = state.rawValue
        return try .decode(JSONSerialization.data(withJSONObject: json))
    }

    @Test(arguments: [
        (OvernightRecovery.State.more, Companion.Mood.doingWell), (.usual, .calm), (.less, .resting),
        (.oneSignal, .attentive), (.disagree, .attentive), (.notEnoughData, .attentive),
    ]) func whatEachResultMeans(state: OvernightRecovery.State, mood: Companion.Mood) throws {
        let fresh = Companion(try snapshot(state), now: morning)
        #expect(fresh.mood == mood && fresh.isFresh)
    }

    @Test func withoutANewNight() throws {
        let s = try snapshot(.more), nextMorning = morning.addingTimeInterval(86_400)
        // The next morning it is an older result: the same mood, but never as if it were new.
        let dated = Companion(s, now: nextMorning)
        #expect(dated.mood == .doingWell && !dated.isFresh)
        #expect(!Companion(s, isEarlier: true, now: morning).isFresh)
        let noon = Companion(s, now: morning.addingTimeInterval(86_400 + 4 * 3600))
        #expect(noon.mood == .waiting && !noon.isFresh)
        for nothing in [nil, RecoverySnapshot.cleared(record: 1, number: 2, now: morning)] {
            let c = Companion(nothing, now: morning)
            #expect(c.mood == .generic && !c.isFresh)
        }
    }

    @Test func movesOnlyWhenItIsSeenAndWanted() throws {
        let c = Companion(try snapshot(.usual), now: morning)
        let all = Companion.Conditions(isVisible: true, isActive: true, isLowPower: false, reducesMotion: false)
        #expect(c.moves(all))
        for change in [\Companion.Conditions.isVisible, \.isActive, \.isLowPower, \.reducesMotion, \.isOnWatchFace] {
            var other = all
            other[keyPath: change].toggle()
            #expect(!c.moves(other))
        }
        // Everything that isn't new stands still, however good the conditions are.
        let s = try snapshot(.more)
        let old = [Companion(s, isEarlier: true, now: morning), Companion(s, now: morning.addingTimeInterval(86_400)), Companion(s, now: morning.addingTimeInterval(3 * 86_400)),
                   Companion(.cleared(record: 1, number: 2, now: morning), now: morning), Companion(nil, now: morning)]
        for c in old { #expect(!c.moves(all)) }
    }

    /// One line, the same whatever the result, and none beside an older one.
    @Test func theToneChangesOneLineOnly() throws {
        for tone in Tone.allCases { for language in ReportLanguage.allCases {
            let lines = try OvernightRecovery.State.allCases.filter { $0 != .notEnoughData }.map {
                tone.line(for: try snapshot($0), isEarlier: false, now: morning, language)
            }
            #expect(Set(lines) == [tone.line(language)])
            #expect(tone.line(for: try snapshot(.notEnoughData), isEarlier: false, now: morning, language) == nil)
            #expect(tone.line(for: try snapshot(.usual), isEarlier: true, now: morning, language) == nil)
            #expect(tone.line(for: try snapshot(.usual), isEarlier: false, now: morning.addingTimeInterval(86_400), language) == nil)
            let text = tone.line(language).lowercased()
            for word in ["great", "good", "bad", "well done", "recover", "stress", "healthy", "很好", "恢复", "压力", "健康"] { #expect(!text.contains(word)) }
        } }
        #expect(Set(Tone.allCases.map { $0.line(.chinese) }).count == 3)
    }
}
