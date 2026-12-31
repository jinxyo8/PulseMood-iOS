import Foundation
@testable import PulseMoodCore
import Testing

@MainActor @Suite struct WatchFaceTests {
    private let file = TodayKeeperTests.File()
    private let now = at("2026-06-01 09:00")
    private final class Count { var draws = 0 }
    private let count = Count()
    private var face: FacePublisher { FacePublisher(file: file) { [count] in count.draws += 1 } }
    private func made(_ state: OvernightRecovery.State = .less, now: Date? = nil) -> RecoverySnapshot { .madeUp(state, now: now ?? self.now, zone: utc) }
    private func hours(_ h: Double) -> Date { now.addingTimeInterval(h * 3600) }

    @Test func endsByItself() throws {
        face.update(.result(made()), isOn: true, hasCharacter: true)
        let plan = FaceContent.plan(file.data, from: now)
        // Made-up results get their date after 6 hours and end after 12.
        #expect(plan.map(\.from) == [now, hours(6), hours(12)])
        #expect(plan.map { $0.shown?.isDated } == [false, true, nil])
        let shown = try #require(plan[0].shown?.content)
        #expect(shown.state == .less && shown.isLimited && shown.hasCharacter && shown.night == LocalDay(now, in: utc))
        #expect(FaceContent.plan(file.data, from: hours(7)).map { $0.shown?.isDated } == [true, nil])
        #expect(FaceContent.plan(file.data, from: hours(12)).map(\.shown) == [nil])
        // The clock was set back.
        #expect(FaceContent.plan(file.data, from: hours(-2)).map(\.shown) == [nil])
    }

    @Test func isThePlainFaceWithoutAReadableResult() {
        for data in [nil, Data(), Data("later".utf8)] { #expect(FaceContent.plan(data, from: now) == [.init(from: now, shown: nil)]) }
    }

    @Test func holdsNoSignalAndNoReason() throws {
        for state in OvernightRecovery.State.allCases {
            face.update(.result(made(state)), isOn: true, hasCharacter: true)
            let data = try #require(file.data), content = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(Set(content.keys) == ["version", "state", "night", "isLimited", "hasCharacter", "madeAt", "datedFrom", "until"])
        }
    }

    @Test func isOffUntilTurnedOn() {
        face.update(.result(made()), isOn: false, hasCharacter: true)
        #expect(file.data == nil && count.draws == 0)
        face.update(.result(made()), isOn: true, hasCharacter: true)
        #expect(file.data != nil && count.draws == 1)
        // Also before it is known what the app shows.
        face.update(.starting, isOn: false, hasCharacter: true)
        #expect(file.data == nil && count.draws == 2)
    }

    @Test func showsNothingTheAppDoesntShow() {
        let none = RecoverySnapshot(.nothingNew(nil), record: 0, number: 1, healthReadAt: now, now: now)
        for page in [WatchKeeper.Page.nothing, .unchecked, .needsUpdate, .noNewNight(none)] {
            face.update(.result(made()), isOn: true, hasCharacter: true)
            face.update(page, isOn: true, hasCharacter: true)
            #expect(file.data == nil)
        }
    }

    @Test func isDrawnAgainOnlyAfterAChange() {
        let first = made()
        for _ in 0..<3 { face.update(.result(first), isOn: true, hasCharacter: true) }
        #expect(count.draws == 1)
        // For a moment at every start it isn't known.
        face.update(.starting, isOn: true, hasCharacter: true)
        #expect(file.data != nil && count.draws == 1)
        face.update(.result(first), isOn: true, hasCharacter: false)
        #expect(count.draws == 2)
        for _ in 0..<3 { face.update(.nothing, isOn: true, hasCharacter: false) }
        #expect(count.draws == 3)
    }

    @Test func anOldResultGoesWhenANewOneCantBeSaved() {
        face.update(.result(made()), isOn: true, hasCharacter: true)
        file.canSave = false
        face.update(.result(made(.more)), isOn: true, hasCharacter: true)
        #expect(file.data == nil && count.draws == 2)
    }

    @Test func aResultThatCantBeDeletedIsEmptied() {
        face.update(.result(made()), isOn: true, hasCharacter: true)
        file.canDelete = false
        for _ in 0..<2 { face.update(.nothing, isOn: true, hasCharacter: true) }
        #expect(file.data == Data() && count.draws == 2)
        // Neither works: tried again next time.
        face.update(.result(made()), isOn: true, hasCharacter: true)
        file.canSave = false
        face.update(.nothing, isOn: true, hasCharacter: true)
        #expect(file.data?.isEmpty == false)
        file.canDelete = true
        face.update(.nothing, isOn: true, hasCharacter: true)
        #expect(file.data == nil)
    }

    /// The whole way: a message brings it, a deletion takes it, and a restart changes nothing.
    @Test func followsTheMessages() throws {
        let result = TodayKeeperTests.File(), place = TodayKeeperTests.File(), snapshot = made()
        let keeper = WatchKeeper(file: result, place: place)
        func update(_ k: WatchKeeper) { face.update(k.page(at: now, in: utc), isOn: true, hasCharacter: true) }
        let message = try JSONEncoder().encode(WatchMessage(snapshot))
        keeper.reconcile(.message(message), now: now)
        update(keeper)
        #expect(count.draws == 1)

        let again = WatchKeeper(file: result, place: place)
        again.open(now: now)
        update(again)
        again.reconcile(.message(message), now: now)
        update(again)
        #expect(file.data != nil && count.draws == 1)

        again.take(try JSONEncoder().encode(WatchMessage(.cleared(record: snapshot.record, number: snapshot.number + 1, now: now))), now: now)
        update(again)
        #expect(file.data == nil && count.draws == 2)
    }

    @Test func smallWordsAreAllDifferent() {
        for language in [ReportLanguage.english, .chinese] {
            let words = OvernightRecovery.State.allCases.map { RecoveryTexts(language).small($0) }
            #expect(Set(words).count == words.count)
            #expect(words.allSatisfy { $0.count <= 8 })
        }
    }
}
