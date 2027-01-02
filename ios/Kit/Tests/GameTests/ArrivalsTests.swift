@testable import Game
import Testing

private let sets = [("base1", "Base Set", 17, 64), ("base2", "Jungle", 3, 32), ("base3", "Fossil", 0, 32)]
private func set(_ i: Int) -> SetInfo { .init(id: sets[i].0, name: sets[i].1) }
/// The server has all of these sets, and this many are unlocked.
private func home(unlocked: Int, _ waiting: [WaitingPack] = []) -> HomeInfo {
    .init(
        waiting: waiting, store: .init(nextPurchase: 1, coinPrice: 60, lanes: (0 ..< unlocked).map { .init(set: set($0), wrapper: design("a"), lastPurchase: 0) }),
        sets: sets.indices.map { .init(set: set($0), seen: sets[$0].2, needed: sets[$0].3) }
    )
}
private let plain = WaitingPack(id: 1, set: set(0), wrapper: design("a")), gift = WaitingPack(id: 2, set: set(1), wrapper: design("a"), isGift: true)

/// As web/src/store/coming.test.ts.
struct ComingTests {
    // r[verify store.coming]
    @Test func aSetThatTheServerHasIsStillToComeUntilItIsUnlocked() {
        #expect(ComingSet.after(home(unlocked: 1)).prefix(3).map(\.set.name) == ["Jungle", "Fossil", "Team Rocket"])
        #expect(ComingSet.after(home(unlocked: 2)).first?.set.name == "Fossil")
    }

    // r[verify store.coming.progress]
    @Test func onlyTheNextSetSaysHowFarItIsByTheCardsOfTheOneBefore() {
        let coming = ComingSet.after(home(unlocked: 1)).map(\.condition)
        #expect(coming[0].words == "17 of 64 commons and uncommons of Base Set")
        #expect(coming.dropFirst().allSatisfy { $0.progress == nil })
        #expect(coming[1].words == "Comes after Jungle")
    }

    @Test func theNextSetSaysSoTooIfTheServerDoesNotHaveItYet() {
        let next = ComingSet.after(home(unlocked: 3))[0]
        #expect(next.set.name == "Team Rocket" && next.condition.words == "0 of 32 commons and uncommons of Fossil")
    }

    @Test func aSetOfTheServerThatTheAppDoesNotKnowComesBeforeTheOnesItDoes() {
        var info = home(unlocked: 3)
        info.sets.append(.init(set: .init(id: "new1", name: "New"), seen: 0, needed: 9))
        #expect(ComingSet.after(info).prefix(2).map(\.set.name) == ["New", "Team Rocket"])
    }
}

/// As web/src/store/arrivals.test.ts.
struct ArrivalsTests {
    private final class Notes {
        var kept: Set<String> = [], fails = false
        var arrivals: Arrivals { Arrivals(seen: kept) { if self.fails { throw Broken() } else { self.kept = $0 } } }
    }
    private let notes = Notes(), now = home(unlocked: 2, [plain, gift])

    @Test func aSetArrivesForAsLongAsItsGiftWaitsAndItWasNotSeenAlsoAfterARestart() {
        #expect(notes.arrivals.of(now) == [gift])
        var arrivals = notes.arrivals
        arrivals.saw("base2")
        #expect(arrivals.of(now).isEmpty && notes.arrivals.of(now).isEmpty)
    }

    @Test func nothingArrivesWithoutAGiftOrOnceThatWasOpened() {
        #expect(notes.arrivals.of(nil).isEmpty)
        #expect(notes.arrivals.of(home(unlocked: 2, [plain])).isEmpty)
    }

    @Test func untilASetWasSeenHomeIsAsItWasBefore() {
        var arrivals = notes.arrivals
        let before = arrivals.before(now)
        #expect(before.waiting == [plain] && before.store.lanes.map(\.set.id) == ["base1"])
        arrivals.saw("base2")
        #expect(arrivals.before(now) == now)
    }

    @Test func aSetArrivesOncePerStartIfThePhoneKeepsNothing() {
        notes.fails = true
        var arrivals = notes.arrivals
        arrivals.saw("base2")
        #expect(arrivals.of(now).isEmpty)
        #expect(notes.arrivals.of(now) == [gift])
    }

    @Test func aSetCallsThePlayerToTheStoreOnceAndStillArrivesIfTheyLeftTooEarly() {
        var arrivals = notes.arrivals
        #expect(arrivals.isCalling(now))
        arrivals.answer(now)
        #expect(!arrivals.isCalling(now) && arrivals.of(now) == [gift])
        #expect(!arrivals.isCalling(home(unlocked: 1, [plain])))
    }
}
