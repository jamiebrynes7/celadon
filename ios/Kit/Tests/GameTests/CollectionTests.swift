import Drawing
import Foundation
@testable import Game
import simd
import Testing

private extension Table {
    var spines: [String] { collection.buttons.map(\.label) }
    /// The pages that have a picture, or are about to.
    var painted: [Sheet] { tab.collected.compactMap { if case let .page(sheet) = $0 { sheet } else { nil } } }
    func has(_ path: String) -> Bool { tab.collected.contains(.image(path)) }
    func point(_ target: Page.Button.Target) throws -> SIMD2<Float> { try #require(collection.buttons.first { $0.id == target }).place }
    func tap(_ target: Page.Button.Target) throws {
        let at = try point(target)
        tap(at.x, at.y)
    }
    /// Puts the finger down and moves it aside.
    func pull(_ dx: Float, seconds: Double = 0.4) { drag([201, 500], [201 + dx, 500], seconds: seconds) }
    var heldCard: Picture.Card? { tab.picture.collection?.cards.last }
}

/// The shelf, the open binder and the card that is held up, without a server.
struct CollectionTests {
    private func table(isCalm: Bool = false, lastPages: LastPages = LastPages()) -> Table { Table(makePack().home, isCalm: isCalm, lastPages: lastPages) }

    // MARK: The shelf

    @Test func everyBinderSaysWhatIsInItAndWhetherItOpens() {
        let table = table()
        table.toShelf(makeShelf(owned: ["base1": Set(0 ..< 102), "base2": [3]], hasJungle: true))
        #expect(table.spines.prefix(3) == ["Open the Base Set binder. 102 of 102 cards. Complete", "Open the Jungle binder. 1 of 64 cards", "Team Rocket. Coming soon"])
        #expect(table.spines.count == 10 && table.collection.buttons.map(\.isOn) == [true, true] + Array(repeating: false, count: 8))
        // The complete one has its tick there.
        #expect(table.collection.counts.map { [$0.id, "\($0.tally.owned)", "\($0.tally.cards)"] } == [["base2", "1", "64"]])
        #expect(table.tab.picture.collection?.ticks.count == 1)
        #expect(table.tab.picture.collection?.binders.count == 10)
    }

    @Test func aCountStandsRightAboveItsBinder() throws {
        let table = table()
        table.toShelf()
        let count = try #require(table.collection.counts.first), spine = try #require(table.collection.buttons.first { $0.id == .spine("base1") })
        #expect(abs(count.place.x - spine.place.x) < 1)
        #expect((0 ... 12).contains(spine.place.y - spine.size.y / 2 - count.place.y))
    }

    @Test func aBinderThatIsNotReadyRocksAndStays() throws {
        let table = table()
        table.toShelf()
        try table.tap(.spine("base2"))
        table.wait(0.1)
        #expect(!table.tab.isResting && table.feels == [.touch] && table.told == ["The Jungle binder isn’t ready yet"])
        #expect(!table.collection.canClose && table.binder == nil)
        table.wait(3)
        #expect(table.tab.isResting)
    }

    @Test func nothingIsThereBeforeTheServerAnswered() {
        let table = table()
        table.tab.turn(to: .collection)
        table.wait(1)
        #expect(!table.collection.isThere && table.collection.buttons.isEmpty)
        table.tap(60, 400)
        table.wait(1)
        #expect(!table.collection.canClose)
    }

    @Test func wordsAreRightBeforeTheFirstFrameIs() {
        let table = table()
        table.tab.turn(to: .collection)
        table.show(makeShelf(hasJungle: true))
        #expect(table.collection.counts.count == 2 && table.spines.count == 10)
    }

    @Test func whatThisVersionDoesNotKnowIsShownAllTheSame() {
        var shelf = makeShelf()
        shelf.collection.sets[0].colour = "no colour"
        shelf.binders["base1"]?.foil = "glitter"
        shelf.binders["base1"]?.pockets[0].rarity = .init(rawValue: "Rare Crystal")
        shelf.binders["base1"]?.pockets[0].owned?.type = "Sound"
        shelf.binders["base1"]?.pockets[0].owned?.firstOn = "long ago"
        let table = table()
        table.openBinder(shelf)
        table.tab.press(.pocket(0))
        table.wait(2)
        #expect(table.collection.held == .init(name: "base1 1", rarity: "Rare Crystal", mark: nil, number: "1/102", pulls: "Pulled on long ago"))
        #expect(table.heldCard != nil)
    }

    @Test func aBinderWithoutAnAnswerOfItsOwnStays() {
        var shelf = makeShelf()
        shelf.binders = [:]
        let table = table()
        table.openBinder(shelf)
        #expect(!table.collection.canClose && table.told.isEmpty)
    }

    // MARK: The binder

    @Test(arguments: [false, true]) func aBinderOpensAndGoesBack(isCalm: Bool) throws {
        let table = table(isCalm: isCalm)
        table.toShelf()
        try table.tap(.spine("base1"))
        table.wait(0.1)
        #expect(table.collection.canClose && table.collection.counts.isEmpty)
        #expect(isCalm == (table.openPage == 0), "without motion it is open at once")
        table.wait(4)
        #expect(table.collection.total == .init(owned: 20, cards: 102) && table.openPage == 0 && table.binder?.opened == 1)
        table.tab.press(.shelf)
        table.wait(0.1)
        #expect(!table.collection.canClose && table.collection.total == nil)
        table.wait(3)
        #expect(table.collection.counts.count == 1 && table.binder == nil && table.tab.isResting)
        #expect(table.painted.isEmpty)
    }

    @Test func onlyPagesNearTheOpenOneHavePictures() {
        let table = table(lastPages: LastPages(["base1": 5]))
        table.openBinder()
        #expect(table.painted.count == 4, "the one on the left, the open one, and one more on either side")
        for _ in 0 ..< 5 {
            table.tab.press(.turn(1))
            table.wait(2)
            #expect(table.painted.count <= 4)
        }
        #expect(table.openPage == 10)
        #expect(Set(table.forgotten.flatMap(\.self)).count >= 4)
    }

    @Test func noFrameWaitsForAPage() {
        let table = table()
        table.holdsPictures = true
        table.openBinder()
        #expect(table.openPage == 0 && table.pages?.first?.art == nil && table.asked.count == 1, "the player can go on")
        table.tab.press(.turn(1))
        table.wait(2)
        #expect(table.openPage == 1)
        table.deliver()
        table.wait(0.1)
        #expect(table.asked.count == 1)
        if case let .page(sheet) = table.asked.first?.art.first { #expect(sheet.pockets.first?.number == "10", "the one that shows comes first") } else { Issue.record("no page was asked for") }
    }

    @Test func aPageWhosePicturesDidNotComeIsTriedAgain() {
        let table = table()
        table.toShelf()
        table.holdsPictures = true
        table.tab.press(.spine("base1"))
        table.wait(0.1)
        table.lost = table.asked[0].art
        table.holdsPictures = false
        table.deliver()
        table.wait(2)
        let before = table.painted.count
        #expect(before >= 2 && table.pages?.first?.art != nil)
        table.holdsPictures = true
        table.wait(5)
        #expect(table.asked.isEmpty)
        table.wait(6)
        #expect(table.asked.map(\.art) == [table.lost])
    }

    @Test func aBinderThatWasPutBackTakesNoPages() {
        let table = table()
        table.toShelf()
        table.holdsPictures = true
        table.tab.press(.spine("base1"))
        table.wait(0.5)
        let late = table.asked[0].art
        table.tab.press(.shelf)
        table.wait(3)
        table.deliver()
        #expect(table.painted.isEmpty && table.forgotten.last == late)
    }

    @Test func newsWhileABinderIsOpenLeavesItAtItsPage() {
        let table = table()
        table.openBinder()
        table.tab.press(.turn(1))
        table.wait(2)
        let before = Set(table.painted)
        table.show(makeShelf(owned: ["base1": Set(0 ..< 21)], hasJungle: true))
        table.wait(1)
        #expect(table.openPage == 1 && table.collection.total?.owned == 21)
        // Card 21 is on the third page.
        #expect(Set(table.painted).subtracting(before).compactMap(\.pockets.first?.number) == ["19"])
        #expect(before.subtracting(table.painted).count == 1)
        #expect(table.label(.pocket(10)) != nil)
    }

    // MARK: Where it was left

    @Test func aBinderOpensWhereItWasLeftAlsoAfterARestart() {
        var kept: [String: Int] = [:]
        let table = table(lastPages: LastPages { kept = $0 })
        table.openBinder(makeShelf(hasJungle: true))
        table.tab.press(.turn(1))
        table.wait(1)
        table.pull(-200, seconds: 0.2)
        table.up(1, 500)
        table.wait(2)
        #expect(table.openPage == 2 && kept == ["base1": 2])
        table.tab.press(.shelf)
        table.wait(3)
        table.tab.press(.spine("base2"))
        table.wait(4)
        #expect(table.openPage == 0, "that is another binder")
        let next = self.table(lastPages: LastPages(kept))
        next.openBinder()
        #expect(next.openPage == 2)
    }

    @Test(arguments: [-1, 12, 400]) func aPageThatTheBinderDoesNotHaveIsTheFirst(page: Int) {
        let table = table(lastPages: LastPages(["base1": page]))
        table.openBinder()
        #expect(table.openPage == 0)
    }

    @Test func nothingElseBreaksIfThePageCannotBeKept() {
        let table = table(lastPages: LastPages { _ in throw Broken() })
        table.openBinder()
        table.tab.press(.turn(1))
        table.wait(2)
        table.tab.press(.shelf)
        table.wait(3)
        table.tab.press(.spine("base1"))
        table.wait(4)
        #expect(table.openPage == 1)
    }

    @Test func everyPageCanBeReachedAndHasItsOwnCards() {
        let table = table()
        table.openBinder()
        var seen: [Page.Button.Target] = []
        for page in 0 ..< 12 {
            let pockets = table.collection.buttons.map(\.id).filter { if case .pocket = $0 { true } else { false } }
            #expect(pockets.count == (page < 11 ? 9 : 3))
            seen += pockets
            let arrows = [-1, 1].map { by in table.collection.buttons.first { $0.id == .turn(by) } }
            #expect(arrows.map { $0?.isOn } == [page > 0, page < 11])
            #expect(arrows.map { $0?.label } == ["Previous page\(page > 0 ? "" : ". This is the first one")", "Next page\(page < 11 ? "" : ". This is the last one")"])
            table.tab.press(.turn(1))
            table.wait(1.5)
        }
        #expect(seen == (0 ..< 102).map { .pocket($0) })
        #expect(table.told.last == "Page 12 of 12")
    }

    @Test func aTapOnAnArrowTurnsThePage() throws {
        let table = table()
        table.openBinder()
        try table.tap(.turn(1))
        table.wait(2)
        #expect(table.openPage == 1 && table.feels.last == .leaf)
        try table.tap(.turn(-1))
        table.wait(2)
        #expect(table.openPage == 0)
    }

    // MARK: The card

    @Test func aCardIsHeldUpWithItsWordsAndPutBack() throws {
        let table = table()
        table.openBinder()
        try table.tap(.pocket(4))
        table.wait(0.1)
        #expect(table.told.last == "base1 5, Common. Pulled 2 times, first on 1 December 2026")
        #expect(table.pages?.first?.out == [4])
        table.wait(2)
        #expect(table.collection.held == .init(name: "base1 5", rarity: "Common", mark: .circle, number: "5/102", pulls: "Pulled 2 times, first on 1 December 2026"))
        #expect(table.collection.buttons.map(\.label) == ["base1 5, Common, 5/102. Pulled 2 times, first on 1 December 2026. Put it back"])
        #expect(table.heldCard?.face == .image("/images/base1-5"), "the large picture is there by now")
        #expect(table.tab.picture.collection?.veil != nil)
        table.tap()
        table.wait(2)
        #expect(table.collection.held == nil && table.heldCard == nil && table.pages?.first?.out == [])
        #expect(table.openPage == 0 && !table.has("/images/base1-5") && table.tab.isResting)
    }

    @Test func aHoloTurnsWithTheFingerAllTheWay() throws {
        let table = table()
        table.openBinder()
        table.tab.press(.pocket(10 - 10))
        table.wait(2)
        #expect(table.heldCard?.foil != nil)
        table.pull(300)
        let model = try #require(table.heldCard).model
        #expect(model.columns.2.z < 0, "its back shows")
        #expect(table.openPage == nil && table.pages?.allSatisfy { $0.curve.tip == 0 || $0.curve.tip > 3.1 } == true, "no page turns behind it")
        table.up(501, 500)
        #expect(table.collection.held != nil)
    }

    @Test func aMissingCardCannotBeHeldUp() throws {
        let table = table(lastPages: LastPages(["base1": 2]))
        table.openBinder()
        #expect(table.label(.pocket(20)) == "21, base1 21, Rare Holo. Missing")
        let feels = table.feels.count
        try table.tap(.pocket(20))
        table.tab.press(.pocket(20))
        table.wait(1)
        #expect(table.collection.held == nil && table.feels.count == feels)
    }

    enum Gone: CaseIterable { case turned, grabbed, closed, left, another }
    @Test(arguments: Gone.allCases) func aCardWhosePictureComesTooLateStaysInItsPocket(gone: Gone) {
        let table = table()
        table.openBinder()
        table.holdsPictures = true
        table.tab.press(.pocket(1))
        table.wait(0.2)
        #expect(table.collection.held == nil && table.asked.count == 1)
        switch gone {
        case .turned: table.tab.press(.turn(1))
        case .grabbed:
            table.down(330, 400)
            table.move(280, 400)
        case .closed: table.tab.press(.shelf)
        case .left: table.tab.turn(to: .packs)
        case .another: table.tab.press(.pocket(2))
        }
        table.wait(0.2)
        table.holdsPictures = false
        table.deliver()
        table.wait(3)
        #expect(table.tab.picture.collection?.cards.count ?? 0 == (gone == .another ? 1 : 0))
        #expect(table.collection.held?.name == (gone == .another ? "base1 3" : nil))
        #expect(!table.has("/images/base1-2-small"))
    }

    @Test func aFingerThatIsDownAsACardComesUpTurnsNoPageBehindIt() {
        let table = table()
        table.openBinder()
        table.holdsPictures = true
        table.tab.press(.pocket(1))
        table.down(330, 400)
        table.holdsPictures = false
        table.deliver()
        table.move(60, 400)
        table.wait(1)
        table.up(60, 400)
        table.wait(1)
        #expect(table.collection.held?.name == "base1 2" && !table.feels.contains(.leaf))
        table.tab.press(.held)
        table.wait(2)
        #expect(table.openPage == 0 && table.tab.isResting)
    }

    @Test func aLargePictureThatComesAfterTheCardWentBackIsForgotten() {
        let table = table()
        table.openBinder()
        table.tab.press(.pocket(1))
        table.tab.press(.held)
        table.wait(2)
        table.holdsPictures = true
        table.tab.press(.pocket(3))
        table.deliver()
        #expect(table.asked.map(\.art) == [[.image("/images/base1-4")]])
        table.wait(1)
        table.tab.press(.held)
        table.wait(2)
        table.deliver()
        #expect(table.forgotten.last == [.image("/images/base1-4")] && table.tab.collected.allSatisfy { $0.path == nil })
    }

    @Test func aCardWithoutAPictureIsHeldUpAsAStandIn() {
        let table = table()
        table.openBinder()
        table.lost = [.image("/images/base1-1-small"), .image("/images/base1-1"), .mask("/masks/base1-1"), .image("/images/back")]
        table.tab.press(.pocket(0))
        table.wait(2)
        if case .plainCard = table.heldCard?.face {} else { Issue.record("it has a picture") }
        #expect(table.heldCard?.foil == nil && table.heldCard?.back == .plainBack)
    }

    // MARK: Leaving

    @Test func leavingTheTabPutsTheCardBackAndLeavesTheBinderOpen() {
        let table = table()
        table.openBinder()
        table.tab.press(.turn(1))
        table.wait(2)
        table.tab.press(.pocket(10))
        table.wait(2)
        table.tab.turn(to: .store)
        table.wait(3)
        #expect(table.tab.picture.collection == nil && table.tab.picture.store != nil && table.tab.isResting)
        table.tab.turn(to: .collection)
        table.show(makeShelf())
        table.wait(2)
        #expect(table.openPage == 1 && table.collection.held == nil && table.pages?.allSatisfy(\.out.isEmpty) == true)
    }

    @Test func aPageInTheHandFallsBackWhenThePlayerLeaves() {
        let table = table()
        table.openBinder()
        table.pull(-250)
        #expect(!table.tab.isResting, "the finger still holds it")
        table.tab.turn(to: .packs)
        table.wait(3)
        table.tab.turn(to: .collection)
        table.show(makeShelf())
        table.wait(2)
        #expect(table.openPage == 0 && table.tab.isResting)
    }

    @Test func aPageInTheAirStaysInTheBinderThatCloses() {
        let table = table()
        table.openBinder()
        table.tab.press(.turn(1))
        table.wait(0.2)
        table.tab.press(.shelf)
        #expect(table.pages?.allSatisfy { $0.curve.tip == 0 || $0.curve.tip == .pi } == true)
        table.wait(3)
        table.tab.press(.spine("base1"))
        table.wait(4)
        #expect(table.openPage == 1)
    }

    // MARK: Cards that are still face down

    /// The server leaves them out of everything, so whatever the app shows follows from its answer alone.
    @Test func nothingTellsThatACardIsStillFaceDownInAPack() {
        func looks(seen: Int) -> (CollectionPage, CollectionPage, [Sheet]) {
            let table = Table(makePack(seen: seen).home)
            table.toShelf()
            let shelf = table.collection
            table.tab.press(.spine("base1"))
            table.wait(4)
            return (shelf, table.collection, table.painted.sorted { $0.pockets[0].number < $1.pockets[0].number })
        }
        let with = looks(seen: 3), without = looks(seen: 0)
        #expect(with.0 == without.0 && with.1 == without.1 && with.2 == without.2)
    }

    @Test func aMissingCardTellsNothingButItsNameNumberAndRarity() throws {
        let table = table(lastPages: LastPages(["base1": 2]))
        table.openBinder()
        let sheet = try #require(table.painted.first { $0.pockets.first?.number == "19" })
        #expect(sheet.pockets[1].card != nil && sheet.pockets[2] == .init(number: "21", name: "base1 21", mark: .shiny))
        #expect(table.collection.total == .init(owned: 20, cards: 102))
    }

    // MARK: Words

    @Test(arguments: [(1, "2026-12-01", "Pulled on 1 December 2026"), (3, "2026-12-28", "Pulled 3 times, first on 28 December 2026"), (2, "soon", "Pulled 2 times, first on soon")])
    func aCardSaysWhenItWasPulled(count: Int, day: String, words: String) {
        #expect(OwnedCard(id: "", type: "", count: count, firstOn: day, isNew: false).pulls == words)
    }
}

struct CollectionLayoutTests {
    private static let screens = [Viewport(width: 375, height: 667, top: 20, bottom: 49), Viewport(width: 402, height: 874, top: 62, bottom: 83), Viewport(width: 440, height: 956, top: 62, bottom: 83)]

    @Test(arguments: screens) func theShelfFits(view: Viewport) {
        let layout = ShelfLayout(view, count: 11), tall = BinderSize.coverH * layout.s, wide = BinderSize.spine * layout.s, px = view.points
        #expect(wide * px >= 38, "a name is too small to read")
        #expect(layout.pitch >= wide, "the binders overlap")
        for spine in layout.spines {
            let at = view.onScreen(spine)
            #expect(at.x - wide * px / 2 >= 0 && at.x + wide * px / 2 <= view.width, "a binder is cut off")
            #expect(at.y - tall * px / 2 >= view.top + 66 && at.y + tall * px / 2 <= view.height - view.bottom)
        }
        #expect(layout.boards[0] - BinderSize.plank > layout.boards[1] + tall, "a board cuts through the binders below it")
    }

    @Test(arguments: screens) func theOpenBinderFits(view: Viewport) {
        let layout = BinderLayout(view), s = layout.s, px = view.points, upper = view.onScreen([0, layout.middle.y + (layout.raise + BinderSize.pageH / 2) * s]).y
        #expect(upper >= view.top + 108, "the pages cover the number of cards")
        #expect(view.onScreen([0, layout.middle.y - BinderSize.coverH / 2 * s]).y <= view.height - view.bottom)
        for (i, arrow) in layout.arrows.enumerated() {
            #expect(arrow.y < layout.raise - BinderSize.pageH / 2 - 0.5 && abs(layout.arrow(i).x) * px + 10 < view.width / 2, "an arrow is on a card or cut off")
        }
        #expect(layout.middle.x + (BinderSize.gutter + BinderSize.pageW) * s <= view.w / 2)
        let grown = view.distance / (view.distance - BinderLayout.nearZ), middle = Viewport.middle + (layout.near.y - Viewport.middle) * grown, tall = Size.cardH * layout.near.s * grown
        #expect(view.onScreen([0, middle + tall / 2]).y >= view.top + 120 && view.onScreen([0, middle - tall / 2]).y <= view.height - view.bottom - 80, "the card held up covers its words")
        #expect(Size.cardW * layout.near.s * grown <= view.w * 0.83)
    }

    @Test func aPocketIsWhereItsCardIs() {
        let layout = BinderLayout(Viewport(bottom: 83))
        for i in 0 ..< 9 {
            let at = layout.lying(i)
            #expect(layout.pocket(under: [at.x, at.y]) == i)
        }
        #expect(layout.lying(0).x < layout.lying(1).x && layout.lying(0).y > layout.lying(3).y)
        #expect(layout.pocket(under: layout.middle) == nil)
    }
}
