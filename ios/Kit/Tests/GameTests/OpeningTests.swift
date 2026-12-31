import Drawing
@testable import Game
import simd
import Testing

struct OpeningTests {
    @Test func aSealedPackIsOpenedCardByCard() {
        let game = Play()
        game.wait(0.8)
        #expect(game.opening.picture.pack?.isTorn == false)
        #expect(game.opening.picture.cards.isEmpty)
        game.toLast()
        #expect(game.seen == Array(1 ... 10))
        #expect(game.opening.picture.pack == nil)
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
        #expect(game.opening.picture.cards.count == 11)
    }

    @Test func aHalfOpenPackGoesOnAtItsNextCard() {
        let game = Play(makePack(seen: 4))
        game.wait(0.4)
        #expect(game.opening.picture.pack?.isTorn == true)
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
            game.opening.skip()
            game.opening.skip()
            game.tap()
            #expect(!game.page.canSkip)
            game.wait(4)
            #expect(game.page.isDone)
            #expect(game.finishes == 1)
            #expect(game.page.earned == 20)
            #expect(game.opening.picture.pack == nil)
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
    private func looks(_ game: Play) -> String {
        let p = game.opening.picture, page = game.page
        func outline(_ c: Picture.Card) -> String { "\(c.model) \(c.bend) \(c.dim) \(c.back)" }
        return [
            "\(p.eye) \(p.light) \(p.environment) \(p.backdrop) \(String(describing: p.burst))", "\(p.sparks)",
            p.pack.map { "\($0.model) \($0.isTorn) \($0.glow) \($0.inside.map(outline))" } ?? "", "\(p.cards.map(outline))",
            "\(page)", "\(game.feels)",
        ].joined(separator: "\n")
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
        #expect(game.opening.picture.cards.contains { showsFace($0) })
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
        game.opening.skip()
        game.watch = { game in
            guard game.page.earned != nil || !game.page.values.isEmpty || !game.page.buttons.isEmpty, game.page.isDone else { return }
            #expect(game.opening.picture.cards.allSatisfy(showsFace))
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
        let straight = game.opening.picture.cards[0].model
        game.opening.down(Touch(x: 200, y: 400, t: game.time))
        game.wait(0.4)
        game.opening.move(Touch(x: 300, y: 400, t: game.time))
        game.wait(0.5)
        #expect(distance(game.opening.picture.cards[0].model.columns.0, straight.columns.0) > 0.3)
        game.opening.up(Touch(x: 300, y: 400, t: game.time))
        game.wait(2)
        #expect(distance(game.opening.picture.cards[0].model.columns.0, straight.columns.0) < 0.05)
        #expect(game.seen.isEmpty)
    }

    @Test func aFingerThatTheSystemTakesAwayDoesNothing() {
        let game = Play()
        game.toStack()
        game.opening.down(Touch(x: 200, y: 400, t: game.time))
        game.opening.up(Touch(x: 200, y: 400, t: game.time + 0.05), isCancelled: true)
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
            game.opening.press(.top)
            game.wait(1.5)
        }
        #expect(game.page.isDone)
        #expect(game.seen == Array(1 ... 11))
        game.opening.press(.card(10))
        #expect(game.page.title == "Card 10")
        game.opening.press(.top)
        #expect(game.page.title == "")
    }

    @Test func theSummaryFitsBetweenTheWordsAndTheButtons() {
        for view in [Viewport(), Viewport(width: 375, height: 667, top: 20, bottom: 0), Viewport(width: 440, height: 956)] {
            let game = Play()
            game.opening.resize(view)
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
        let cards = games.map { $0.opening.picture.cards[0].model }
        for other in cards.dropFirst() {
            for i in 0 ..< 4 { #expect(distance(cards[0][i], other[i]) < 0.35, "\(cards[0]) \(other)") }
        }
        #expect(games.allSatisfy { $0.seen == [1] })
    }

    @Test func theCardsWaitForTheirPictures() {
        let game = Play(isLoaded: false)
        game.wait(5)
        #expect(game.page.hint == "Loading cards")
        #expect(game.opening.picture.pack != nil)
        #expect(game.page.buttons.isEmpty)
        game.opening.load()
        game.toStack()
        #expect(game.page.hint == "Tap to turn it over")
        #expect(game.page.buttons.count == 1)
    }

    @Test func skippingWaitsForThePicturesToo() {
        let game = Play(isLoaded: false)
        game.wait(0.5)
        game.opening.skip()
        game.wait(2)
        #expect(!game.page.isDone && game.page.hint == "Loading cards")
        #expect(game.page.canLeave && game.finishes == 0, "the pictures may never come, and the pack can be carried on with")
        game.opening.load()
        game.wait(3)
        #expect(game.page.isDone && game.finishes == 1)
    }

    @Test func missingPicturesHaveStandIns() {
        let pack = makePack(), front = Art.image("/images/front"), gone: Set<Art> = [.image("/images/0"), .mask("/masks/10")]
        let game = Play(pack, missing: [front], isLoaded: false)
        game.opening.load(without: gone)
        game.wait(0.5)
        if case .plainWrapper = game.opening.picture.pack?.front {} else { Issue.record("the wrapper has no stand-in") }
        #expect(game.opening.picture.pack?.back == .image("/images/rear"))
        game.toSummary()
        let cards = game.opening.picture.cards
        #expect(cards.allSatisfy { !gone.contains($0.face) && $0.foil == nil })
        #expect(cards.contains { if case .plainCard(name: "Card 0", _, _) = $0.face { true } else { false } })
    }

    @Test func withLessMotionNothingFlashes() {
        let calm = Play(isCalm: true), usual = Play()
        var flashes: [Float] = [0, 0], isStill = true
        calm.watch = {
            let p = $0.opening.picture
            flashes[0] = max(flashes[0], p.backdrop.flash)
            // Dust always hangs in the air.
            isStill = isStill && p.sparks.dropFirst(Sparks.dust).allSatisfy { $0.place.w == 0 } && (p.burst?.t ?? -1) < 0
        }
        usual.watch = { flashes[1] = max(flashes[1], $0.opening.picture.backdrop.flash) }
        for game in [calm, usual] {
            game.toLast()
            game.wait(1)
            game.tap()
            let before = game.opening.picture.cards[0].model.columns.0
            game.wait(0.4)
            let turn = game.opening.picture.cards[0].model.columns.0
            // It shivers around the axis that points at the player, and shrinks a little either way.
            #expect((abs(turn.y - before.y) < 1e-4) == (game === calm))
            game.wait(3)
            #expect(game.page.mark == .coins(2))
        }
        #expect(calm.opening.picture.eye == [0, Viewport.middle, Viewport().distance])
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
        game.opening.down(Touch(x: 200, y: 400, t: game.time))
        game.wait(0.4)
        game.opening.move(Touch(x: 260, y: 400, t: game.time))
        game.wait(0.5)
        #expect(game.feels.contains(.hit))
        #expect(game.feels[before...].contains { if case .glint = $0 { true } else { false } })
    }
}
