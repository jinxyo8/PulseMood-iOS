import Foundation
@testable import PulseMoodCore
import Testing

@MainActor @Suite struct WatchFaceTests {
    private let file = TodayKeeperTests.File(), mark = TodayKeeperTests.File()
    private let now = at("2026-06-01 09:00")
    private final class Count { var draws = 0 }
    private let count = Count()
    private var face: FacePublisher { FacePublisher(file: file, mark: mark) { [count] in count.draws += 1 } }
    private func made(_ state: OvernightRecovery.State = .less, now: Date? = nil) -> RecoverySnapshot { .madeUp(state, now: now ?? self.now, zone: utc) }
    private func moments(from now: Date) -> [FaceContent.Moment] { FaceContent.plan(.found(file.data), from: now).moments }
    private func hours(_ h: Double) -> Date { now.addingTimeInterval(h * 3600) }

    @Test func endsByItself() throws {
        face.update(.result(made()), isOn: true, hasCharacter: true)
        let plan = moments(from: now)
        // Made-up results get their date after 6 hours and end after 12.
        #expect(plan.map(\.from) == [now, hours(6), hours(12)])
        #expect(plan.map { $0.shown?.isDated } == [false, true, nil])
        let shown = try #require(plan[0].shown?.content)
        #expect(shown.state == .less && shown.isLimited && shown.hasCharacter && shown.night == LocalDay(now, in: utc))
        #expect(moments(from: hours(7)).map { $0.shown?.isDated } == [true, nil])
        #expect(moments(from: hours(12)).map(\.shown) == [nil])
        // The clock was set back.
        #expect(moments(from: hours(-2)).map(\.shown) == [nil])
    }

    @Test func isThePlainFaceWithoutAReadableResult() {
        let nothing = [FaceContent.Moment(from: now, shown: nil)]
        for data in [nil, Data(), Data("later".utf8)] {
            let plan = FaceContent.plan(.found(data), from: now)
            #expect(plan.moments == nothing && plan.again == nil)
        }
        // Only a passing failure is worth another look.
        let locked = FaceContent.plan(.failedForNow, from: now), forbidden = FaceContent.plan(.failed, from: now)
        #expect(locked.moments == nothing && locked.again == hours(0.25))
        #expect(forbidden.moments == nothing && forbidden.again == nil)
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
        #expect(file.data == Data() && count.draws == 2 && mark.data == nil)
    }

    /// Neither works, so it stays to be done, also after a restart. Drawing would only show the same again.
    @Test func whatCouldntBeRemovedIsTriedAgain() {
        face.update(.result(made()), isOn: true, hasCharacter: true)
        (file.canDelete, file.canSave) = (false, false)
        for _ in 0..<3 { face.update(.nothing, isOn: true, hasCharacter: true) }
        #expect(file.data?.isEmpty == false && mark.data != nil && count.draws == 1)
        file.canDelete = true
        face.update(.nothing, isOn: true, hasCharacter: true)
        #expect(file.data == nil && mark.data == nil && count.draws == 2)
    }

    /// The app ends after the change and before the system was asked to draw. The next start asks, whatever the change was.
    @Test(arguments: ["deletion", "switched off", "replacement"]) func anInterruptedChangeIsFinished(_ change: String) {
        let next = made(.more), page = change == "deletion" ? WatchKeeper.Page.nothing : .result(change == "replacement" ? next : made()), isOn = change != "switched off"
        face.update(.result(made()), isOn: true, hasCharacter: true)
        #expect(count.draws == 1)
        // As it was at the moment `draw` would have been called.
        var fileThen: Data?, markThen: Data?
        FacePublisher(file: file, mark: mark) { [file, mark] in (fileThen, markThen) = (file.data, mark.data) }.update(page, isOn: isOn, hasCharacter: true)
        #expect(markThen != nil)
        (file.data, mark.data) = (fileThen, markThen)

        // While the page is still starting, only a face that is off can be finished.
        face.update(.starting, isOn: isOn, hasCharacter: true)
        #expect(count.draws == (isOn ? 1 : 2))
        for _ in 0..<2 { face.update(page, isOn: isOn, hasCharacter: true) }
        #expect(count.draws == 2 && mark.data == nil)
        #expect((file.data == nil) == (change != "replacement"))
    }

    /// Ended even earlier: begun, but nothing changed yet.
    @Test func aChangeThatWasOnlyBegunIsMade() {
        face.update(.result(made()), isOn: true, hasCharacter: true)
        mark.data = Data("begun".utf8)
        face.update(.nothing, isOn: true, hasCharacter: true)
        #expect(file.data == nil && mark.data == nil && count.draws == 2)
    }

    @Test func aMarkThatCantBeSavedStopsNothing() {
        mark.canSave = false
        face.update(.result(made()), isOn: true, hasCharacter: true)
        face.update(.nothing, isOn: true, hasCharacter: true)
        #expect(file.data == nil && count.draws == 2)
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
            // Limited data is seen in every place.
            for state in OvernightRecovery.State.allCases {
                let texts = RecoveryTexts(language)
                #expect(texts.small(state, isLimited: true) != texts.small(state))
                #expect(texts.line(state, isLimited: true) != texts.line(state, isLimited: false) && texts.line(state, isLimited: true).count <= 23)
            }
        }
    }
}
