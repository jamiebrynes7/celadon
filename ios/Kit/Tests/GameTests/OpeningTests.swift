import Drawing
@testable import Game
import simd
import Testing

struct OpeningTests {
    @Test func aSealedPackIsOpenedCardByCard() {
        let game = Play()
        #expect(game.tab.picture.packs.isEmpty, "the ball leaves only the cards")
        game.wait(0.1)
        #expect(game.tab.picture.cards.count == 11)
        game.toLast()
        #expect(game.seen == Array(1 ... 10))
        #expect(game.tab.picture.packs.isEmpty)
        game.tap()
        game.wait(4)
        #expect(game.seen == Array(1 ... 11))
        #expect(game.page.title == "Card 10")
        #expect(game.finishes == 0)
        game.tap()
        game.wait(2)
        #expect(game.finishes == 1)
        #expect(game.page.isDone)
        #expect(game.page.earned == 20)
        #expect(game.page.values.map(\.id) == Array(1 ... 10))
        #expect(game.tab.picture.cards.count == 11)
    }

    @Test func aHalfOpenPackGoesOnAtItsNextCard() {
        let game = Play(makePack(seen: 4))
        game.wait(0.4)
        #expect(game.tab.picture.packs.first?.isTorn == true)
        game.toStack()
        #expect(game.page.buttons[0].label == "Card 5 of 11, face down. Turn it over")
        game.tap()
        #expect(game.seen == [5])
    }

    @Test func aPackWithAllCardsSeenGoesToTheSummary() {
        let game = Play(makePack(seen: 11))
        game.wait(3)
        #expect(game.page.isDone)
        #expect(game.finishes == 1)
    }

    @Test func skippingLeadsToTheSummaryOnce() {
        for seconds in [0.2, 1.6, 4] {
            let game = Play()
            game.wait(seconds)
            #expect(game.page.canSkip)
            game.tab.skip()
            game.tab.skip()
            game.tap()
            #expect(!game.page.canSkip)
            game.wait(4)
            #expect(game.page.isDone)
            #expect(game.finishes == 1)
            #expect(game.page.earned == 20)
            #expect(game.tab.picture.packs.isEmpty)
        }
    }

    // MARK: Nothing may hint at a card that is face down

    /// Two packs that differ in nothing but what is still face down.
    private func twins(seen: Int = 0) -> (Play, Play) {
        let dull = (0 ..< 11).map { card($0) }
        var bright = dull
        for i in max(seen, 1) ..< 11 { bright[i] = card(i + 100, isNew: true, isHolo: i == 10, type: "Water") }
        return (Play(makePack(seen: seen, cards: dull)), Play(makePack(seen: seen, cards: bright)))
    }

    /// All of a frame that a player could see or feel, but for the pictures on what faces away.
    private func looks(_ game: Table) -> String {
        var p = game.tab.picture
        func hide(_ card: inout Picture.Card) {
            guard !showsFace(card) else { return }
            card.face = card.back
            card.foil = nil
        }
        for i in p.cards.indices { hide(&p.cards[i]) }
        for i in p.packs.indices { for j in p.packs[i].inside.indices { hide(&p.packs[i].inside[j]) } }
        return "\(p)\n\(game.tab.screen)\n\(game.feels)\n\(game.tab.isBusy) \(game.tab.isOpening)"
    }

    @Test func untilTheFirstCardEveryPackLooksTheSame() {
        let (one, other) = twins()
        for _ in 0 ..< 300 {
            one.wait(one.dt)
            other.wait(other.dt)
            #expect(looks(one) == looks(other))
        }
        #expect(!one.page.buttons.isEmpty)
    }

    /// From the table on, with an answer that is there at once, one that comes while the ball wobbles, and a late one.
    @Test(arguments: [0, 1.5, 6], [false, true]) func theBallSaysNothingOfWhatIsInThePack(answer: Double, isCalm: Bool) {
        let packs = [makePack(cards: (0 ..< 11).map { card($0) }), makePack(cards: (0 ..< 11).map { card($0 + 100, isNew: true, isHolo: $0 > 4, type: "Water") })]
        let games = packs.map { Table($0.home, isCalm: isCalm) }
        for game in games { game.tab.press(game.table.buttons[0].id) }
        for frame in 0 ..< 700 {
            if frame == Int(answer * 60) { for (game, pack) in zip(games, packs) { game.tab.answer(pack) } }
            // The pictures come later still.
            if frame == Int(answer * 60) + 30 { for game in games { game.tab.load(1) } }
            for game in games { game.step() }
            #expect(looks(games[0]) == looks(games[1]))
        }
        #expect(games.allSatisfy { $0.page.buttons.count == 1 && $0.seen.isEmpty })
    }

    @Test func aHalfOpenPackSaysNothingOfWhatIsLeft() {
        let (one, other) = twins(seen: 10)
        for game in [one, other] { game.toStack() }
        #expect(one.page.buttons[0].label == "Last card, face down. Turn it over")
        for _ in 0 ..< 300 {
            one.wait(one.dt)
            other.wait(other.dt)
            #expect(looks(one) == looks(other))
        }
        // It shivers before it turns.
        for game in [one, other] {
            game.tap()
            game.wait(0.5)
        }
        #expect(looks(one) == looks(other))
    }

    @Test func aMarkComesOnlyOnceTheFaceShows() {
        let game = Play()
        game.toStack()
        game.tap()
        #expect(game.page.mark == nil)
        game.wait { $0.page.mark != nil }
        #expect(game.page.mark == .new)
        #expect(game.tab.picture.cards.contains { showsFace($0) })
        game.flick()
        #expect(game.page.mark == nil)
        #expect(game.page.title == "")
        game.wait(0.5)
        game.tap()
        game.wait(1)
        #expect(game.page.mark == .coins(2))
    }

    @Test func theLastCardsMarkWaitsUntilItsSpinIsOver() {
        let game = Play()
        game.toLast()
        game.tap()
        game.wait { $0.seen.last == 11 }
        let turned = game.time
        #expect(game.page.mark == nil)
        game.tap()
        #expect(game.finishes == 0, "an impatient tap doesn’t skip past it")
        game.wait { $0.page.mark != nil }
        #expect(game.time - turned >= 1.1)
    }

    @Test func afterSkippingNothingIsMarkedBeforeAllFacesShow() {
        let game = Play()
        game.toStack()
        game.tab.skip()
        game.watch = { game in
            guard game.page.earned != nil || !game.page.values.isEmpty || !game.page.buttons.isEmpty, game.page.isDone else { return }
            #expect(game.tab.picture.cards.allSatisfy(showsFace))
        }
        game.wait(4)
        #expect(game.page.earned == 20)
    }

    private func showsFace(_ card: Picture.Card) -> Bool { card.model.columns.2.z > 0 }

    // MARK: Fingers

    @Test func aTapTurnsAndAFlickPutsAway() {
        let game = Play()
        game.toStack()
        game.tap()
        game.wait(1)
        game.tap()
        #expect(game.page.hint == "Flick for the next card")
        #expect(game.page.title == "Card 0")
        game.flick(-1)
        #expect(game.page.buttons[0].label.contains("Card 2 of 11, face down"))
        #expect(game.seen == [1])
    }

    @Test func aDragTurnsTheCardAndLettingGoTurnsItBack() {
        let game = Play()
        game.toStack()
        let straight = game.tab.picture.cards[0].model
        game.tab.down(Touch(x: 200, y: 400, t: game.time))
        game.wait(0.4)
        game.tab.move(Touch(x: 300, y: 400, t: game.time))
        game.wait(0.5)
        #expect(distance(game.tab.picture.cards[0].model.columns.0, straight.columns.0) > 0.3)
        game.tab.up(Touch(x: 300, y: 400, t: game.time))
        game.wait(2)
        #expect(distance(game.tab.picture.cards[0].model.columns.0, straight.columns.0) < 0.05)
        #expect(game.seen.isEmpty)
    }

    @Test func aFingerThatTheSystemTakesAwayDoesNothing() {
        let game = Play()
        game.toStack()
        game.tab.down(Touch(x: 200, y: 400, t: game.time))
        game.tab.up(Touch(x: 200, y: 400, t: game.time + 0.05), isCancelled: true)
        #expect(game.seen.isEmpty)
    }

    @Test func aCardOfTheSummaryIsHeldUpAndPutBack() throws {
        let game = Play()
        game.toSummary()
        let button = try #require(game.page.buttons.first { $0.id == .card(3) })
        game.tap(button.place.x, button.place.y)
        #expect(game.page.title == "Card 3")
        #expect(game.page.mark == .coins(2))
        game.wait(1)
        game.tap()
        #expect(game.page.title == "")
        game.wait(1)
        #expect(game.page.isDone && game.finishes == 1)
    }

    @Test func thePagesButtonsPlayAWholeOpening() {
        let game = Play()
        game.toStack()
        for _ in 0 ..< 60 where !game.page.isDone {
            #expect(game.page.buttons.count == 1)
            game.tab.press(.top)
            game.wait(1.5)
        }
        #expect(game.page.isDone)
        #expect(game.seen == Array(1 ... 11))
        game.tab.press(.card(10))
        #expect(game.page.title == "Card 10")
        game.tab.press(.top)
        #expect(game.page.title == "")
    }

    @Test func theSummaryFitsBetweenTheWordsAndTheButtons() {
        for view in [Viewport(), Viewport(width: 375, height: 667, top: 20, bottom: 0), Viewport(width: 440, height: 956)] {
            let game = Play()
            game.tab.resize(view)
            game.toSummary()
            game.wait(2)
            #expect(game.page.buttons.count == 11)
            for button in game.page.buttons {
                #expect(button.place.x - button.size.x / 2 > 0 && button.place.x + button.size.x / 2 < view.width)
                #expect(button.place.y - button.size.y / 2 > view.top + 44 && button.place.y + button.size.y / 2 < view.height - view.bottom - 60)
            }
        }
    }

    // MARK: Time and pictures

    @Test func howOftenItDrawsMakesNoDifference() {
        let games = [30.0, 60, 120].map { rate in
            let game = Play()
            game.dt = 1 / rate
            game.wait(6)
            game.tap()
            game.wait(0.3)
            return game
        }
        let cards = games.map { $0.tab.picture.cards[0].model }
        for other in cards.dropFirst() {
            for i in 0 ..< 4 { #expect(distance(cards[0][i], other[i]) < 0.35, "\(cards[0]) \(other)") }
        }
        #expect(games.allSatisfy { $0.seen == [1] })
    }

    @Test func theCardsWaitForTheirPictures() {
        let game = Play(isLoaded: false)
        game.wait(5)
        #expect(game.page.hint == "Loading cards")
        #expect(game.tab.picture.cards.count == 11)
        #expect(game.page.buttons.isEmpty)
        game.tab.load(1)
        game.toStack()
        #expect(game.page.hint == "Tap to turn it over")
        #expect(game.page.buttons.count == 1)
    }

    @Test func skippingWaitsForThePicturesToo() {
        let game = Play(isLoaded: false)
        game.wait(0.5)
        game.tab.skip()
        game.wait(2)
        #expect(!game.page.isDone && game.page.hint == "Loading cards")
        #expect(game.page.canLeave && game.finishes == 0, "the pictures may never come, and the pack can be carried on with")
        game.tab.load(1)
        game.wait(3)
        #expect(game.page.isDone && game.finishes == 1)
    }

    @Test func missingPicturesHaveStandIns() {
        let pack = makePack(seen: 1), front = Art.image("/images/front"), gone: Set<Art> = [.image("/images/0"), .mask("/masks/10")]
        let game = Play(pack, missing: [front], isLoaded: false)
        game.tab.load(1, without: gone)
        game.wait(0.5)
        if case .plainWrapper = game.tab.picture.packs.first?.front {} else { Issue.record("the wrapper has no stand-in") }
        #expect(game.tab.picture.packs.first?.back == .image("/images/rear"))
        game.toSummary()
        let cards = game.tab.picture.cards
        #expect(cards.allSatisfy { !gone.contains($0.face) && $0.foil == nil })
        #expect(cards.contains { if case .plainCard(name: "Card 0", _, _) = $0.face { true } else { false } })
    }

    @Test(arguments: [false, true]) func theRaysOfTheLastCardGoOnAsTheyBegan(wasCalm: Bool) throws {
        let game = Play(isCalm: wasCalm)
        game.toLast()
        game.wait(1)
        game.tap()
        game.wait(1)
        let before = try #require(game.tab.picture.burst).t
        game.tab.isCalm = !wasCalm
        game.wait(0.5)
        let after = try #require(game.tab.picture.burst).t
        #expect((before >= 0) == !wasCalm)
        #expect(wasCalm ? after == before : after > before + 0.4)
    }

    @Test func withLessMotionNothingFlashes() {
        let calm = Play(isCalm: true), usual = Play()
        var flashes: [Float] = [0, 0], isStill = true
        calm.watch = {
            let p = $0.tab.picture
            flashes[0] = max(flashes[0], p.backdrop?.flash ?? 0)
            // Dust always hangs in the air.
            isStill = isStill && p.sparks.dropFirst(Sparks.dust).allSatisfy { $0.place.w == 0 } && (p.burst?.t ?? -1) < 0
        }
        usual.watch = { flashes[1] = max(flashes[1], $0.tab.picture.backdrop?.flash ?? 0) }
        for game in [calm, usual] {
            game.toLast()
            game.wait(1)
            game.tap()
            let before = game.tab.picture.cards[0].model.columns.0
            game.wait(0.4)
            let turn = game.tab.picture.cards[0].model.columns.0
            // It shivers around the axis that points at the player, and shrinks a little either way.
            #expect((abs(turn.y - before.y) < 1e-4) == (game === calm))
            game.wait(3)
            #expect(game.page.mark == .coins(2))
        }
        #expect(calm.tab.picture.eye == [0, Viewport.middle, Viewport().distance])
        #expect(flashes[0] == 0)
        #expect(isStill)
        #expect(flashes[1] > 0.1)
    }

    @Test func aHoloTicksAsItIsTurnedInTheLight() {
        let game = Play()
        game.toLast()
        game.tap()
        game.wait(4)
        let before = game.feels.count
        game.tab.down(Touch(x: 200, y: 400, t: game.time))
        game.wait(0.4)
        game.tab.move(Touch(x: 260, y: 400, t: game.time))
        game.wait(0.5)
        #expect(game.feels.contains(.hit))
        #expect(game.feels[before...].contains { if case .glint = $0 { true } else { false } })
    }

    /// Those at the same distance would flicker where they overlap.
    @Test func theCardsThatFallOffTheScreenKeepDistancesOfTheirOwn() {
        let game = Play()
        game.toStack()
        game.tab.skip()
        game.wait(4)
        func places() -> [SIMD2<Float>] {
            let p = game.tab.picture
            return p.cards.map { card in
                let at = card.model.columns.3, part = p.eye.z / (p.eye.z - at.z)
                return [at.x * part, p.eye.y + (at.y - p.eye.y) * part]
            }
        }
        let before = places()
        game.tab.leaveOpening()
        game.tab.show(.init(store: .init(nextPurchase: 1, coinPrice: 60, lanes: [])))
        #expect(before.count == 11 && zip(before, places()).allSatisfy { distance($0, $1) < 0.01 }, "nothing jumps")
        for _ in 0 ..< 40 {
            game.step()
            let depths = game.tab.picture.cards.map(\.model.columns.3.z).sorted()
            #expect(zip(depths, depths.dropFirst()).allSatisfy { $1 - $0 > 0.1 } && depths[0] > 1)
        }
    }
}
