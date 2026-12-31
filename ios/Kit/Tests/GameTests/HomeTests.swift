import Drawing
@testable import Game
import simd
import Testing

private func pack(_ id: Int, _ set: String, _ look: String = "a") -> WaitingPack { .init(id: id, set: .init(id: set, name: set), wrapper: .init(id: look, name: look, tint: "#000000")) }
private func torn(_ id: Int, seen: Int = 4) -> HalfOpenPack { .init(id: id, set: .init(id: "one", name: "one"), wrapper: .init(id: "a", name: "a", tint: "#000000"), cards: 11, seen: seen) }
private func lane(_ set: String) -> Lane { .init(set: .init(id: set, name: set), wrapper: .init(id: "a", name: "a", tint: "#000000"), lastPurchase: 0) }
private func home(_ waiting: [WaitingPack], _ halfOpen: [HalfOpenPack] = [], lanes: [String] = ["one", "two", "three"]) -> HomeInfo {
    .init(waiting: waiting, halfOpen: halfOpen, store: .init(nextPurchase: 1, coinPrice: 60, lanes: lanes.map(lane)))
}

struct PilesTests {
    @Test func packsLieInAPilePerSetInTheOrderOfTheStoreWithTheNewestOnTop() {
        let piles = SetPile.of([pack(9, "one"), pack(3, "two"), pack(4, "one", "b"), pack(5, "one")], lanes: [lane("one"), lane("two")])
        #expect(piles.map(\.set.id) == ["one", "two"])
        #expect(piles.map { $0.packs.map(\.id) } == [[4, 5, 9], [3]])
    }

    @Test func aSetThatTheStoreNoLongerHasComesLast() {
        #expect(SetPile.of([pack(1, "gone"), pack(2, "one")], lanes: [lane("one")]).map(\.set.id) == ["one", "gone"])
    }
}

struct TableTests {
    /// The middle of the ball on the screen.
    private func ball(_ table: Table) -> SIMD2<Float> {
        let at = table.tab.picture.ball!.model.columns.3
        return Viewport().onScreen([at.x, at.y])
    }

    /// To within a point.
    private func isSame(_ a: TablePage, _ b: TablePage) -> Bool {
        a.hint == b.hint && a.piles.map(\.count) == b.piles.map(\.count) && a.halfOpen?.words == b.halfOpen?.words && a.buttons.map(\.id) == b.buttons.map(\.id)
            && a.buttons.map(\.label) == b.buttons.map(\.label) && zip(a.buttons, b.buttons).allSatisfy { distance($0.place, $1.place) < 1 }
    }

    private let full = home([pack(1, "one"), pack(2, "one"), pack(3, "one"), pack(4, "one"), pack(5, "two")], [torn(6), torn(7, seen: 10)])

    @Test func aTableHasItsPilesAndHalfOpenPacks() {
        let table = Table(full), page = table.table
        #expect(page.piles.map(\.name) == ["one", "two"])
        #expect(page.piles.map(\.count) == [4, 1])
        #expect(page.halfOpen?.words == "2 to finish")
        #expect(page.empty == nil)
        #expect(page.hint == "Drag a pack onto the Poké Ball")
        #expect(table.tab.picture.packs.count == 3 + 1 + 2, "three of a pile are drawn")
        #expect(table.tab.picture.packs.filter(\.isTorn).count == 2)
        // A torn pack clears the depth, so it may share its order with nothing.
        let orders = table.tab.picture.packs.filter(\.isTorn).map(\.order)
        #expect(Set(orders).count == 2 && table.tab.picture.packs.allSatisfy { $0.isTorn || $0.order < orders.min()! })
        #expect(table.tab.picture.backdrop == nil)
    }

    @Test func voiceOverFindsEveryPackAndOpensIt() {
        #expect(Table(full).table.buttons.map(\.label) == [
            "Open a one pack. 4 waiting", "Open a two pack. 1 waiting", "Carry on with the a pack. 7 cards left", "Carry on with the a pack. 1 card left",
        ])
        for (target, choice) in [(Page.Button.Target.pile("one"), Session.Choice.waiting(4)), (.pile("two"), .waiting(5)), (.halfOpen(6), .halfOpen(6)), (.halfOpen(7), .halfOpen(7))] {
            let table = Table(full)
            table.tab.press(target)
            #expect(table.chosen == [choice])
            #expect(table.tab.isBusy)
        }
    }

    @Test func aTableWithoutPacksSaysSo() {
        let table = Table(home([]))
        #expect(table.table.empty != nil && table.table.piles.isEmpty && table.table.buttons.isEmpty && table.table.hint == "")
        #expect(table.tab.picture.packs.isEmpty && table.tab.picture.ball != nil)
    }

    @Test func aPackDraggedToTheBallIsTheOneThatOpens() {
        let table = Table(full), pile = table.table.piles[0]
        table.drag(pile.place, ball(table))
        #expect(table.took == 1 && table.chosen.isEmpty, "the player still has it")
        #expect(table.table.piles.map(\.count) == [3, 1])
        #expect(table.tab.picture.packs.count == 3 + 1 + 2 + 1, "another one shows at the bottom of the pile")
        let at = ball(table)
        table.up(at.x, at.y)
        #expect(table.chosen == [.waiting(4)])
        table.wait(1)
        table.tab.answer(makePack())
        table.tab.load(1)
        table.wait(4)
        #expect(table.tab.isOpening)
        #expect(table.feels == [.shut, .wobble, .wobble, .wobble, .burst])
        #expect(table.page.buttons.count == 1)
    }

    @Test func aPackLetGoOfElsewhereGoesBack() {
        let table = Table(full), before = table.table, from = before.piles[0].place
        for isCancelled in [false, true] {
            let to = isCancelled ? ball(table) : from + [60, -60]
            table.drag(from, to)
            table.up(to.x, to.y, isCancelled: isCancelled)
            table.wait(2)
            #expect(table.chosen.isEmpty && !table.tab.isBusy)
            #expect(isSame(table.table, before))
            #expect(table.tab.isResting)
        }
    }

    @Test func aTapOpensAPackToo() {
        let table = Table(full), at = table.table.halfOpen!.place - [0, 60]
        table.tap(at.x - 5, at.y)
        #expect(table.chosen == [.halfOpen(6)])
        table.tab.answer(makePack(seen: 4))
        table.tab.load(1)
        table.wait(1.5)
        #expect(table.tab.isOpening)
        #expect(table.feels.allSatisfy { $0 == .out }, "a torn pack is only passed on")
    }

    /// Before the ball has shut, while it wobbles, and long after.
    @Test(arguments: [0.1, 1, 2, 8]) func aPackThatFailsToOpenIsLetOut(after seconds: Double) {
        let table = Table(full), before = table.table
        table.tab.press(.pile("one"))
        table.wait(seconds)
        #expect(table.table.hint == "" && table.table.piles[0].count == 3)
        table.tab.refuse()
        table.tab.trouble = "It didn’t open"
        #expect(table.table.hint == "", "the ball still has it")
        table.wait(2.5)
        #expect(table.table.hint == "It didn’t open")
        table.tab.trouble = nil
        #expect(table.letOut == 1 && !table.tab.isBusy && !table.tab.isOpening)
        #expect(isSame(table.table, before))
        #expect(table.tab.isResting)
        table.tab.press(.pile("one"))
        #expect(table.chosen == [.waiting(4), .waiting(4)])
    }

    @Test func theBallWaitsForAsLongAsItTakes() {
        let table = Table(full)
        table.tab.press(.pile("one"))
        table.wait(60)
        #expect(table.tab.isBusy && !table.tab.isOpening)
        #expect(table.feels == [.shut, .wobble, .wobble, .wobble])
        #expect(table.tab.picture.ball?.open ?? 1 < 0.01)
    }

    @Test func whatComesWhileTheBallIsBusyWaits() {
        let table = Table(full)
        table.tab.press(.pile("one"))
        table.tab.show(home([]))
        #expect(table.table.piles.map(\.count) == [3, 1])
    }

    @Test func aNewPackFliesOntoItsPile() {
        let table = Table(home([pack(1, "one")]))
        table.tab.show(home([pack(1, "one"), pack(2, "one")]))
        table.step()
        let heights = table.tab.picture.packs.map(\.model.columns.3.y)
        #expect(heights[1] < heights[0] - 5, "it comes from below")
        #expect(!table.tab.isResting)
        table.wait(2.5)
        #expect(abs(table.tab.picture.packs[1].model.columns.3.y - heights[0]) < 0.5)
        #expect(table.table.piles.map(\.count) == [2])
        #expect(table.tab.isResting)
    }

    @Test func anotherTabPutsBackWhatThePlayerHolds() {
        let table = Table(full), before = table.table, from = before.piles[0].place
        table.drag(from, ball(table))
        table.tab.letGo()
        // The finger may still move and leave.
        table.tab.move(Touch(x: 200, y: 200, t: table.time))
        table.up(200, 200)
        table.wait(2)
        #expect(isSame(table.table, before) && table.chosen.isEmpty)
    }

    @Test func afterAnOpeningTheTableIsBack() {
        let table = Table(full)
        table.tab.press(.pile("two"))
        table.tab.answer(makePack())
        table.tab.load(1)
        table.wait(5)
        table.tab.skip()
        table.wait(3)
        #expect(table.finishes == 1)
        table.tab.leaveOpening()
        table.tab.show(home([pack(1, "one")]))
        #expect(!table.tab.isOpening)
        table.wait(3)
        #expect(table.table.piles.map(\.count) == [1])
        #expect(table.tab.picture.cards.isEmpty && table.tab.picture.backdrop == nil)
        #expect(table.tab.isResting)
    }

    private let sets = (1 ... 7).map(String.init)
    private var wide: HomeInfo { home(sets.enumerated().map { pack($0.offset + 1, $0.element) }, lanes: sets) }

    @Test func aRowThatDoesNotFitScrollsAndOnlyADragUpwardsTakesAPack() {
        let table = Table(wide), first = table.table.piles[0].place
        table.drag(first + [80, 0], first + [-40, 0])
        table.up(first.x - 40, first.y)
        table.wait(1.5)
        #expect(table.took == 0 && table.chosen.isEmpty)
        #expect(table.table.piles[0].place.x < first.x - 90)
        let there = table.table.piles[2]
        table.drag(there.place, ball(table))
        let at = ball(table)
        table.up(at.x, at.y)
        #expect(table.chosen == [.waiting(3)])
    }

    @Test func aPileThatVoiceOverComesToScrollsIntoView() {
        let table = Table(wide)
        #expect(table.table.piles[6].place.x > 402)
        // Its button is there all the same.
        #expect(table.table.buttons.allSatisfy { $0.place.x > 0 && $0.place.x < 402 })
        table.tab.reveal(.pile("7"))
        table.wait(2)
        #expect(table.table.piles[6].place.x < 402 - table.table.piles[6].size.x / 2)
    }

    @Test func anotherTabLetsGoOfTheRowToo() {
        let table = Table(wide), first = table.table.piles[0].place
        table.drag(first + [80, 0], first + [-40, 0])
        table.tab.letGo()
        table.wait(2)
        #expect(table.tab.isResting)
        table.tab.reveal(.pile("7"))
        table.wait(2)
        #expect(table.table.piles[6].place.x < 402)
    }

    @Test func theLightOfTheBurstStaysWhereItIsWhenTheTabsGo() throws {
        let table = Table(full)
        table.tab.press(.pile("one"))
        table.tab.answer(makePack())
        while !table.tab.isOpening { table.step() }
        let before = try #require(table.tab.picture.veil)
        table.tab.resize(Viewport(bottom: 34))
        table.step()
        let after = try #require(table.tab.picture.veil)
        #expect(after.ball == before.ball)
    }

    @Test func picturesOfAnotherPackAreNotTakenForThoseOfTheOpenOne() {
        let table = Table(full)
        table.tab.press(.pile("one"))
        table.tab.load(1)
        table.tab.answer(makePack())
        table.tab.load(2)
        while !table.tab.isOpening { table.step() }
        table.tab.load(2)
        table.wait(3)
        #expect(table.page.hint == "Loading cards")
        table.tab.load(1)
        table.wait(3)
        #expect(table.page.hint != "Loading cards" && !table.page.buttons.isEmpty)
    }

    @Test func aTableThatRestsStaysTheSame() {
        let table = Table(full)
        #expect(table.tab.isResting)
        let before = table.tab.picture
        table.wait(20)
        let after = table.tab.picture
        #expect(table.tab.isResting)
        #expect(zip(before.packs, after.packs).allSatisfy { distance($0.model.columns.3, $1.model.columns.3) < 0.01 })
        #expect(distance(before.ball!.model.columns.3, after.ball!.model.columns.3) < 0.01 && before.ball?.lit == after.ball?.lit)
    }

    @Test func aTableRestsInASteadyHandButNotInATurningOne() {
        let table = Table(full)
        func hold(_ angle: (Double) -> Double, for seconds: Double) {
            for _ in 0 ..< Int(seconds * 60) {
                let a = Float(angle(table.time))
                table.tab.tilt(gravity: [sin(a), -0.7 * cos(a), -0.7 * cos(a)], at: table.time)
                table.step()
            }
        }
        hold({ 0.002 * sin($0 * 40) }, for: 2)
        #expect(table.tab.isResting)
        hold({ 0.4 * sin($0 * 3) }, for: 1)
        #expect(!table.tab.isResting)
        hold({ _ in 0 }, for: 4)
        #expect(table.tab.isResting)
    }

    @Test(arguments: [false, true]) func lessMotionTakesTheCalmWay(isAskedForLater: Bool) {
        let table = Table(full, isCalm: !isAskedForLater)
        table.tab.isCalm = true
        table.tab.press(.pile("one"))
        table.tab.answer(makePack())
        table.tab.load(1)
        var wobble: Float = 0
        for _ in 0 ..< 200 {
            table.step()
            wobble = max(wobble, abs(table.tab.picture.ball?.wobble ?? 0))
        }
        #expect(wobble == 0 && table.tab.isOpening)
        #expect(table.feels == [.shut, .burst])
    }
}

struct ScrollTests {
    private func pass(_ scroll: inout Scroll, _ seconds: Float) { for _ in 0 ..< Int(seconds * 60) { scroll.step(1 / 60) } }

    private func swipe(_ dx: Float, _ seconds: Float) -> Scroll {
        var scroll = Scroll()
        scroll.bound(40)
        scroll.grab()
        let steps = Int((seconds * 60).rounded())
        for i in 1 ... steps {
            scroll.drag(dx * Float(i) / Float(steps))
            scroll.step(1 / 60)
        }
        scroll.release()
        pass(&scroll, 2)
        return scroll
    }

    @Test func aFlickCoastsOnAndASlowDragStaysWhereItWasLetGo() {
        #expect(swipe(-4, 0.1).x > 8)
        #expect((3.5 ... 5).contains(swipe(-4, 2).x))
    }

    @Test func pastTheEndItGivesALittleAndComesBack() {
        var scroll = Scroll()
        scroll.bound(40)
        scroll.grab()
        scroll.drag(30)
        pass(&scroll, 0.5)
        #expect((-2.5 ... -1).contains(scroll.x))
        scroll.release()
        pass(&scroll, 2)
        #expect(abs(scroll.x) < 0.05 && scroll.isResting)
    }

    @Test func anotherScreenKeepsTheSamePartInView() {
        var scroll = Scroll()
        scroll.bound(40)
        scroll.go(to: 20)
        pass(&scroll, 2)
        scroll.bound(30)
        #expect(abs(scroll.x - 15) < 0.05)
    }
}
