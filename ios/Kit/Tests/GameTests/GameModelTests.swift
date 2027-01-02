import Drawing
import Foundation
@testable import Game
import simd
import Testing

/// What the phone keeps of the sets that arrived, over a restart.
private final class Kept { var seen: Set<String> = [], fails = false }

/// Plays the whole game against a server that isn't there, with a clock of its own.
@MainActor private final class Player {
    let server = FakeServer(), kept = Kept(), pictures = Gate()
    private(set) var game: GameModel!
    private(set) var feels: [Feel] = [], news: [String] = [], wanted: [Set<Art>] = [], sketched: [Set<Art>] = [], forgotten: [Set<Art>] = []
    private var time = 0.0

    init() { start() }

    /// As when the app was closed: only the server and what the phone keeps are still there.
    func start(isCalm: Bool = false) {
        let kept = kept, pictures = pictures
        game = GameModel(
            server: server, arrivals: Arrivals(seen: kept.seen) { if kept.fails { throw Broken() } else { kept.seen = $0 } },
            phone: .init(
                load: { [weak self] in
                    self?.wanted.append($0)
                    await pictures.pass()
                    return []
                },
                sketch: { [weak self] in self?.sketched.append($0) }, drop: { _ in }, forget: { [weak self] in self?.forgotten.append($0) }, feel: { [weak self] in self?.feels.append($0) }, announce: { [weak self] in self?.news.append($0) },
                now: { [weak self] in self?.time ?? 0 }, wait: { [weak self] in
                    self?.time += $0
                    await Task.yield()
                }
            ), view: Viewport(bottom: 83), seed: 1, isCalm: isCalm
        )
    }

    /// Plays on for these seconds, while answers come in.
    func wait(_ seconds: Double = 2) async {
        for _ in 0 ..< Int(seconds * 60) {
            time += 1 / 60
            game.step(1 / 60)
            for _ in 0 ..< 3 { await Task.yield() }
        }
    }
    func wait(_ what: Comment, _ isSo: () -> Bool, _ place: SourceLocation = #_sourceLocation) async {
        for _ in 0 ..< 200 where !isSo() { await wait(0.1) }
        #expect(isSo(), what, sourceLocation: place)
    }

    func toStore() async {
        await game.refresh()
        game.turn(to: .store)
        await wait()
    }

    var store: StorePage { if case let .store(page) = game.screen { page } else { StorePage() } }
    var table: TablePage { if case let .table(page) = game.screen { page } else { TablePage() } }
    var labels: [String] { store.buttons.map(\.label) }
    /// How many packs hang in the store, or come or go.
    var hanging: Int { game.picture.store?.packs.count ?? 0 }

    func tap(_ at: SIMD2<Float>) {
        game.down(Touch(x: at.x, y: at.y, t: time))
        game.up(Touch(x: at.x, y: at.y, t: time + 0.05))
    }

    /// Opens the pack on top of a pile, and goes on to its summary.
    func finishAPack() async {
        game.press(.pile("base1"))
        await wait("the cards") { game.isOpening }
        game.skip()
        await wait("the summary") { if case let .opening(page) = game.screen { page.isDone } else { false } }
        await wait(1)
    }
}

@MainActor struct StoreTests {
    private let player = Player()
    private var game: GameModel { player.game }
    private var server: FakeServer { player.server }

    private func look(_ set: String = "base1") async {
        game.press(.peg(set))
        await player.wait(1)
    }

    // r[verify store.front.next]
    // r[verify store.coming]
    // r[verify store.coming.progress]
    @Test func voiceOverFindsEveryPackWithItsPriceAndEveryHangerWithItsCondition() async {
        server.hasJungle = true
        await player.toStore()
        #expect(player.labels.prefix(4) == [
            "Look at the Base Set pack with venusaur. 1 ticket or 60 coins", "Look at the Jungle pack with scyther. 1 ticket or 60 coins",
            "Team Rocket, coming soon. 0 of 32 commons and uncommons of Jungle. Turn it over", "Gym Heroes, coming soon. Comes after Team Rocket. Turn it over",
        ])
        #expect(player.labels.count == 2 + 8)
        #expect(player.store.buttons.allSatisfy { $0.place.x > 0 && $0.place.x < 402 })
        #expect(player.hanging == 2)
        #expect(game.picture.store?.stock.count == 2 * 3, "behind them are plain sheets")
    }

    @Test func aTapBringsAPackNearAndAnotherPutsItBack() async {
        await player.toStore()
        player.tap([201, 420])
        await player.wait(1)
        #expect(player.store.hint == "Tap to put it back")
        #expect(player.store.offer == .init(price: 60, takesTicket: true, takesCoins: true))
        #expect(player.store.buttons.map(\.label) == ["Put it back"])
        #expect((game.picture.store?.dark ?? 0) > 0.5)
        player.tap([201, 420])
        await player.wait(8)
        #expect(player.store.offer == nil && player.store.hint == "" && game.picture.store?.dark == 0)
        #expect(server.purchases.isEmpty && game.isResting)
    }

    @Test func theFingerTurnsThePackThatIsNearToItsBack() async throws {
        await player.toStore()
        await look()
        game.down(Touch(x: 100, y: 420, t: 0))
        for i in 1 ... 27 {
            game.move(Touch(x: 100 + Float(i) * 10, y: 420, t: Double(i) / 60))
            await player.wait(1 / 60)
        }
        game.up(Touch(x: 370, y: 420, t: 1))
        await player.wait(2)
        let pack = try #require(game.picture.store?.packs.max { $0.model.columns.3.z < $1.model.columns.3.z })
        #expect(pack.model.columns.2.z < 0, "its back shows")
        #expect(pack.hasBack && player.store.offer != nil)
    }

    @Test(arguments: [(Payment.ticket, 4, 600), (.coins, 5, 540)]) func aPackIsTakenAndTheNextOneComesToTheFront(payment: Payment, tickets: Int, coins: Int) async {
        await player.toStore()
        await look()
        await game.pay(with: payment)
        #expect(game.home?.tickets == tickets && game.home?.coins == coins)
        await player.wait(0.2)
        #expect(player.labels.first?.hasPrefix("Look") == false && player.store.offer == nil, "its peg is bare for a moment")
        await player.wait(3)
        #expect(player.labels.first == "Look at the Base Set pack with blastoise. 1 ticket or 60 coins")
        #expect(player.news == ["The Base Set pack with venusaur is under Packs"])
        #expect(player.feels == [.touch, .got])
        #expect(player.hanging == 1 && game.picture.store?.shades.isEmpty == true)
        game.turn(to: .packs)
        await player.wait()
        #expect(player.table.piles.map(\.count) == [4])
        #expect(server.waiting.last?.wrapper.id == "venusaur")
    }

    @Test func twoQuickTapsBuyOnePack() async {
        await player.toStore()
        await look()
        server.sales.hold()
        let taps = [Payment.ticket, .ticket, .coins].map { payment in Task { await game.pay(with: payment) } }
        await player.wait(1)
        server.sales.release()
        for tap in taps { await tap.value }
        #expect(server.purchases == [1] && server.tickets == 4 && server.balance == 600)
    }

    // r[verify store.app.retry]
    @Test func aPurchaseWithoutAnAnswerIsAskedAgainWithItsNumberAndPaysOnce() async {
        await player.toStore()
        await look()
        // Home can't be had either, so the pack stays near.
        server.trouble = [.lostAfter]
        server.failsHome = true
        await game.pay(with: .ticket)
        await player.wait(1)
        #expect(player.store.hint == "That didn’t work. Try it again" && player.store.offer != nil)
        server.failsHome = false
        await game.pay(with: .ticket)
        await player.wait()
        #expect(server.purchases == [1, 1] && server.taken.count == 1 && server.tickets == 4)
        #expect(game.home?.tickets == 4 && game.home?.waiting.count == 4 && player.store.hint == "")
    }

    // r[verify store.app.lost-answer]
    @Test func aPurchaseWhoseAnswerWasLostIsSaidToHaveWorkedAndThePackIsGone() async {
        await player.toStore()
        await look()
        server.trouble = [.lostAfter]
        await game.pay(with: .ticket)
        await player.wait()
        #expect(player.store.hint == "It worked after all. The pack is under Packs")
        #expect(player.store.offer == nil && player.labels.first?.contains("blastoise") == true)
        // The next touch is about something else.
        player.tap([201, 420])
        await player.wait(0.5)
        #expect(player.store.hint == "Tap to put it back")
    }

    // r[verify store.app.lost-answer]
    @Test func aPurchaseWhoseAnswerWasLostIsNoNewsOnceThePlayerTurnedToSomethingElse() async {
        await player.toStore()
        await look()
        server.trouble = [.lostAfter]
        server.failsHome = true
        await game.pay(with: .ticket)
        game.press(.near)
        server.failsHome = false
        await game.refresh()
        await player.wait()
        #expect(player.store.hint == "" && player.labels.first?.contains("blastoise") == true)
    }

    // r[verify store.app.taken-elsewhere]
    @Test func aPackThatAnotherDeviceTookIsRefusedAndTheNewOneComesToTheFront() async {
        server.hasJungle = true
        await player.toStore()
        await look()
        // Of another set, so this number can't be for this pack any more.
        server.sell(of: .init(id: "base2", name: "Jungle"))
        await game.pay(with: .ticket)
        await player.wait(0.3)
        #expect(player.store.hint == "The store changed on another device. Try it again")
        #expect(server.taken.count == 1 && server.tickets == 4)
        // The pack that is near is still the one in front, and the peg of the other set has its new one.
        #expect(player.store.offer != nil)
        await game.pay(with: .ticket)
        #expect(server.purchases == [1, 2] && server.tickets == 3)
    }

    // r[verify store.app.gone]
    @Test func aPackThatIsNearLeavesIfAnotherDeviceTakesIt() async {
        await player.toStore()
        await look()
        server.sell()
        await game.refresh()
        await player.wait()
        #expect(player.store.offer == nil && player.labels.first?.contains("blastoise") == true)
    }

    // r[verify store.app.number]
    @Test func theNumberIsTheOneThatCameWithThePackOnScreen() async {
        await player.toStore()
        await look()
        server.sell()
        // The news is known, but waits for its pictures, so the store still shows the pack from before.
        player.pictures.hold()
        let news = Task { await game.refresh() }
        while !player.pictures.isInUse { await Task.yield() }
        let paying = Task { await game.pay(with: .ticket) }
        while server.purchases.isEmpty { await Task.yield() }
        player.pictures.release()
        await news.value
        await paying.value
        #expect(server.purchases == [1] && server.taken.count == 1)
    }

    @Test func anAnswerFromBeforeAPurchaseDoesNotUndoIt() async {
        await player.toStore()
        await look()
        server.answers.hold()
        let late = Task { await game.refresh() }
        while !server.answers.isInUse { await Task.yield() }
        let paying = Task { await game.pay(with: .ticket) }
        await player.wait(0.5)
        #expect(game.home?.tickets == 4 && game.home?.waiting.count == 4)
        server.answers.release()
        await late.value
        await paying.value
        #expect(game.home?.tickets == 4 && game.home?.waiting.count == 4)
    }

    @Test func whatCannotBeAffordedShowsAsSuchAndAsksForNothing() async {
        server.tickets = 0
        server.balance = 59
        await player.toStore()
        await look()
        #expect(player.store.offer == .init(price: 60, takesTicket: false, takesCoins: false))
        await game.pay(with: .ticket)
        await game.pay(with: .coins)
        #expect(server.purchases.isEmpty)
    }

    @Test func aHangerTurnsOverAndBack() async throws {
        await player.toStore()
        func faces() -> Float { game.picture.store?.hangers.first?.model.columns.2.z ?? 0 }
        #expect(faces() > 0)
        game.press(.peg("base2"))
        await player.wait(3)
        #expect(faces() < 0 && game.picture.store?.hangers.first?.back == .hangerBack(before: "Base Set", .init(seen: 17, needed: 64)))
        // Whoever comes back finds its front.
        game.turn(to: .packs)
        game.turn(to: .store)
        await player.wait(3)
        #expect(faces() > 0)
    }

    @Test func theWallStopsWithAPackInTheMiddle() async throws {
        await player.toStore()
        let first = player.store.buttons[0].place.x
        game.down(Touch(x: 300, y: 420, t: 0))
        for i in 1 ... 10 {
            game.move(Touch(x: 300 - Float(i) * 18, y: 420, t: Double(i) / 60))
            await player.wait(1 / 60)
        }
        game.up(Touch(x: 120, y: 420, t: 1))
        await player.wait(3)
        #expect(player.store.buttons[0].place.x < first - 100)
        #expect(player.store.buttons.contains { abs($0.place.x - 201) < 1 })
        game.reveal(.peg("base4"))
        await player.wait(3)
        #expect(abs(try #require(player.store.buttons.last).place.x - 201) < 1)
        await player.wait(6)
        #expect(game.isResting)
    }

    @Test func leavingPutsThePackBackAndForgetsTheTrouble() async {
        await player.toStore()
        await look()
        server.trouble = [.lostBefore]
        await game.pay(with: .ticket)
        #expect(game.trouble != nil)
        game.turn(to: .packs)
        await player.wait(3)
        #expect(game.trouble == nil && player.table.hint == "Drag a pack onto the Poké Ball" && game.picture.store == nil)
        game.turn(to: .store)
        await player.wait(2)
        #expect(player.store.offer == nil && player.store.hint == "")
        #expect(game.picture.table == nil)
    }

    @Test func onlyWhatIsOnScreenIsDrawn() async {
        await player.toStore()
        await player.wait(1)
        let p = game.picture
        #expect(p.table == nil && p.ball == nil && p.packs.isEmpty && p.backdrop == nil)
        #expect((p.store?.pegs.count ?? 99) <= 3)
    }
}

/// How a set arrives that was just unlocked.
@MainActor struct ArrivalTests {
    private let player = Player()
    private var game: GameModel { player.game }

    private func finishTheSet() async {
        player.server.unlocksJungle = true
        await game.refresh()
        await player.wait(1)
        await player.finishAPack()
    }

    @Test func aSetArrivesInTheStoreAfterThePackThatCompletedTheOneBefore() async throws {
        await finishTheSet()
        game.close()
        #expect(game.tab == .store)
        await player.wait(0.5)
        #expect(game.home?.store.lanes.count == 1 && game.home?.waiting.count == 2, "home is as before it")
        #expect(player.labels.contains { $0.hasPrefix("Jungle, coming soon") })
        await player.wait("the banner") { player.store.banner != nil }
        #expect(player.store.banner == .init(title: "Jungle set unlocked!", words: "Have a gift pack on the house!"))
        await player.wait("the gift") { player.labels.contains("Take the Jungle gift pack") }
        #expect(player.feels.suffix(2) == [.touch, .got])
        // It waits there.
        await player.wait(20)
        #expect(player.kept.seen.isEmpty)
        game.press(.peg("base2"))
        #expect(player.news.last == "The Jungle pack is under Packs")
        #expect(player.kept.seen == ["base2"])
        await player.wait(3)
        #expect(player.store.banner == nil && player.labels.contains { $0.hasPrefix("Look at the Jungle pack with scyther") })
        game.turn(to: .packs)
        await player.wait()
        #expect(game.tab == .packs && player.table.piles.map(\.name) == ["Base Set", "Jungle"])
        player.start()
        await game.refresh()
        await player.wait()
        #expect(game.tab == .packs && player.table.piles.count == 2)
    }

    @Test func itCallsThePlayerToTheStoreAtTheNextStartToo() async {
        player.server.unlockJungle()
        await game.refresh()
        #expect(game.tab == .store)
        await player.wait("the gift") { player.labels.contains("Take the Jungle gift pack") }
        player.tap([201, 420])
        #expect(player.kept.seen == ["base2"])
    }

    @Test func whoeverLeavesBeforeTheHangerDropsSeesItOnTheNextVisit() async {
        player.server.unlockJungle()
        await game.refresh()
        await player.wait(0.5)
        game.turn(to: .packs)
        await player.wait(2)
        #expect(game.tab == .packs, "it calls only once")
        #expect(player.table.piles.map(\.name) == ["Base Set"] && player.kept.seen.isEmpty)
        game.turn(to: .store)
        await player.wait("the gift") { player.labels.contains("Take the Jungle gift pack") }
    }

    @Test func whoeverLeavesLaterHasTheGiftUnderPacks() async {
        player.server.unlockJungle()
        await game.refresh()
        await player.wait("the banner") { player.store.banner != nil }
        game.turn(to: .packs)
        await player.wait(2)
        #expect(player.kept.seen == ["base2"] && player.table.piles.count == 2)
    }

    @Test func ifItCannotBeKeptItArrivesAgainAfterARestartAndNotBefore() async {
        player.kept.fails = true
        player.server.unlockJungle()
        for _ in 0 ..< 2 {
            player.start()
            await game.refresh()
            await player.wait("the gift") { player.labels.contains("Take the Jungle gift pack") }
            game.press(.peg("base2"))
            await player.wait(1)
            game.turn(to: .packs)
            await player.wait(1)
            #expect(game.tab == .packs && player.table.piles.count == 2)
        }
    }

    @Test func withLessMotionTheGiftHangsThereAtOnce() async {
        player.start(isCalm: true)
        player.server.unlockJungle()
        await game.refresh()
        await player.wait(0.2)
        #expect(player.labels.contains("Take the Jungle gift pack") && player.store.banner != nil)
    }

    @Test func theBannerMakesWayForTheWordsOfAnotherPack() async {
        player.server.unlockJungle()
        await game.refresh()
        await player.wait("the gift") { player.labels.contains("Take the Jungle gift pack") }
        #expect(player.news == ["Jungle set unlocked! Have a gift pack on the house!"])
        game.press(.peg("base1"))
        await player.wait(1)
        #expect(player.store.offer != nil && player.store.hint == "Tap to put it back" && player.store.banner == nil)
        game.press(.near)
        await player.wait(1)
        #expect(player.store.banner != nil && player.news.count == 1)
    }

    @Test func aNewPriceIsOnTheTagsToo() async {
        await player.toStore()
        player.server.price = 80
        await game.refresh()
        await player.wait(1)
        #expect(player.labels.contains { $0.hasSuffix("80 coins") })
        #expect(game.picture.store?.signs.contains(.tag(set: "Base Set", .price(80))) == true)
    }

    @Test func theStoreIsAtRestAfterTheCollection() async {
        await player.toStore()
        game.press(.peg("base1"))
        await player.wait(1)
        #expect(game.picture.store?.dark ?? 0 > 0.3)
        game.turn(to: .collection)
        await player.wait()
        game.turn(to: .store)
        await player.wait(0.1)
        #expect(game.picture.store?.dark ?? 1 < 0.1)
        #expect(abs(game.picture.store?.packs.first?.model.columns.3.z ?? 9) < 0.5)

        game.press(.peg("base2"))
        await player.wait(1)
        game.turn(to: .collection)
        await player.wait()
        game.turn(to: .store)
        await player.wait(0.1)
        #expect(game.picture.store?.hangers.first?.model.columns.2.z ?? 0 > 0.9 * (game.picture.store?.pegs.first?.model.columns.2.z ?? 9))
    }

    @Test(arguments: [false, true]) func noFrameWaitsForASign(isAfterAPack: Bool) async {
        if isAfterAPack {
            await finishTheSet()
            game.close()
        } else {
            player.server.unlockJungle()
            await game.refresh()
        }
        var drawn: Set<Art> = []
        for _ in 0 ..< 80 {
            await player.wait(0.1)
            drawn.formUnion(game.picture.store?.signs ?? [])
        }
        #expect(player.labels.contains("Take the Jungle gift pack") && drawn.count > 5)
        #expect(drawn.subtracting(player.wanted.reduce([]) { $0.union($1) }).isEmpty)
    }

    @Test(arguments: [Tabs.Kind.packs, .store]) func aSetWaitsWhileAnotherScreenCoversTheGame(over tab: Tabs.Kind) async {
        await game.refresh()
        await player.wait(1)
        game.turn(to: tab)
        await player.wait(1)
        #expect(game.cover())
        player.server.unlockJungle()
        await game.refresh()
        await player.wait(5)
        #expect(game.tab == tab)
        #expect(!player.labels.contains("Take the Jungle gift pack"))
        game.uncover()
        await player.wait(5)
        #expect(game.tab == .store)
        #expect(player.labels.contains("Take the Jungle gift pack"))
    }

    @Test func theSyncIsToldOnlyIfTheServerReadsTodoist() async {
        #expect(game.sync == nil)
        await game.refresh()
        #expect(game.home != nil && game.sync == nil)
        player.server.sync = Sync(syncedAt: nil, isStale: true)
        await game.refresh()
        #expect(game.sync?.title == "Todoist sync isn’t working")
    }

    @Test func theGameStandsStillBehindAnotherScreen() async {
        await game.refresh()
        await player.wait(1)
        #expect(game.cover() && game.isCovered)
        func shown() -> [simd_float4x4] { game.picture.packs.map(\.model) }
        let before = shown(), (screen, coins) = (game.screen, game.coins?.amount)
        game.tilt(gravity: [0, -1, 0], at: 1)
        game.tilt(gravity: [0.4, -0.9, 0], at: 1.1)
        player.server.balance += 12
        player.server.unlockJungle()
        await game.refresh()
        await player.wait(3)
        #expect(!before.isEmpty && shown() == before && game.screen == screen && game.coins?.amount == coins)
        game.uncover()
        await player.wait(0.5)
        #expect(!game.isCovered && shown() != before)
    }

    @Test func newsDuringAnArrivalDoesNotDisturbIt() async {
        player.server.unlockJungle()
        await game.refresh()
        for _ in 0 ..< 12 {
            await player.wait(0.3)
            await game.refresh()
        }
        #expect(player.labels.contains("Take the Jungle gift pack"))
        #expect(player.feels.count { $0 == .got } == 1)
    }
}

/// When the game asks the server, and what it does with the answers.
@MainActor struct GameModelTests {
    private let player = Player()
    private var game: GameModel { player.game }

    @Test func newsArrivesByItselfForAsLongAsThePlayerLooks() async {
        let looking = Task { await game.live() }
        await player.wait(1)
        #expect(game.home?.tickets == 5)
        #expect(game.countdown != nil)
        player.server.tickets = 6
        await player.wait("the ticket") { game.home?.tickets == 6 }
        looking.cancel()
        await looking.value
        player.server.tickets = 7
        await player.wait(3)
        #expect(game.home?.tickets == 6)
    }

    @Test func aServerThatCannotBeReachedIsToldAndAskedAgain() async {
        player.server.failsHome = true
        let looking = Task { await game.live() }
        await player.wait(0.5)
        #expect(game.problem == "No answer" && game.home == nil)
        player.server.failsHome = false
        await player.wait("the packs") { game.home != nil }
        #expect(game.problem == nil)
        looking.cancel()
    }

    @Test func nothingIsPressedOrLeftOverBehindTheCollection() async {
        await player.toStore()
        game.turn(to: .collection)
        await player.wait()
        #expect(game.tab == .collection && game.picture.store == nil)
        game.press(.pile("base1"))
        player.tap([201, 700])
        #expect(!game.isBusy && !game.isOpening)
        game.turn(to: .packs)
        #expect(game.picture.store == nil)
        await player.wait(2)
        #expect(player.table.piles.count == 1)
    }

    @Test func savingIsOverOnceTheServerHasWhatWasTurnedOver() async {
        await game.refresh()
        await player.wait(1)
        game.press(.pile("base1"))
        await player.wait("the cards") { game.isOpening }
        game.skip()
        await player.wait(0.1)
        await game.finishSaving()
        #expect(!game.isSaving)
    }

    @Test func theTabStaysWhileTheBallHasAPack() async {
        await game.refresh()
        await player.wait(1)
        player.server.answers.hold()
        game.press(.pile("base1"))
        game.turn(to: .store)
        #expect(game.tab == .packs && game.refusals == 1)
        player.server.answers.release()
    }

    @Test func aPackThatDoesNotOpenIsBackOnTheTableWithItsReason() async {
        await game.refresh()
        await player.wait(1)
        player.server.trouble = [.lostBefore]
        game.press(.pile("base1"))
        await player.wait(5)
        #expect(!game.isBusy && player.table.hint == "The pack didn’t open. Try it again" && player.table.piles.map(\.count) == [3])
    }

    @Test func aFinishedPackIsCountedIntoTheBalanceBackAtTheTable() async {
        await game.refresh()
        await player.wait(1)
        await player.finishAPack()
        #expect(game.coins?.amount == 600)
        game.close()
        await player.wait(0.5)
        #expect(game.coins?.amount == 600 && game.coins?.gain == 20)
        await player.wait(3)
        #expect(game.coins?.amount == 620 && game.coins?.gain == nil)
        #expect(player.table.piles.map(\.count) == [2])
    }

    @Test func whatIsShownNextIsLoadedWhileThePlayerLooksAtTheSummary() async {
        player.server.unlocksJungle = true
        await game.refresh()
        await player.wait(1)
        await player.finishAPack()
        #expect(player.wanted.last?.contains(.tag(set: "Jungle", .price(60))) == true)
    }
}

private extension Picture.Store {
    /// What is printed on its tags and hangers.
    var signs: Set<Art> { Set(pegs.map(\.label) + hangers.flatMap { [$0.front, $0.back] }) }
}

/// The collection with the server behind it.
@MainActor struct CollectionModelTests {
    private let player = Player()
    private var game: GameModel { player.game }
    private var server: FakeServer { player.server }
    private var page: CollectionPage { if case let .collection(page) = game.screen { page } else { CollectionPage() } }

    private func toShelf() async {
        await game.refresh()
        game.turn(to: .collection)
        await player.wait("the shelf") { page.isThere }
        await player.wait()
    }
    private func open(_ set: String = "base1") async {
        game.press(.spine(set))
        await player.wait("the binder") { page.buttons.contains { $0.id == .pocket(0) } }
    }

    @Test func theShelfIsAskedForWhenThePlayerTurnsToIt() async {
        await toShelf()
        #expect(page.counts.map(\.tally.owned) == [20])
        server.owned["base1"]?.insert(50)
        await game.refresh()
        await player.wait(0.5)
        #expect(page.counts.map(\.tally.owned) == [21])
    }

    @Test func itIsThereAtOnceBecauseItWasFetchedAhead() async {
        let looking = Task { await game.live() }
        await player.wait(1)
        looking.cancel()
        server.failsShelf = true
        game.turn(to: .collection)
        await player.wait(0.5)
        #expect(page.isThere && page.counts.count == 1)
    }

    @Test func aServerThatDoesNotAnswerIsToldAndAskedAgain() async {
        server.failsShelf = true
        await game.refresh()
        game.turn(to: .collection)
        await player.wait(1)
        #expect(!page.isThere && game.problem == "No answer")
        server.failsShelf = false
        await game.refresh()
        await player.wait(1)
        #expect(page.isThere && game.problem == nil)
    }

    /// Otherwise the answer would be missing them.
    @Test func cardsThatWereJustTurnedOverAreSavedBeforeTheCollectionIsAskedFor() async {
        await game.refresh()
        await player.wait(1)
        game.press(.pile("base1"))
        await player.wait("the cards") { game.isOpening }
        server.saves.hold()
        game.skip()
        await player.wait(1)
        game.close()
        game.turn(to: .collection)
        await player.wait(1)
        #expect(server.looks == 0)
        server.saves.release()
        await player.wait("the shelf") { page.isThere }
        #expect(server.looks > 0)
    }

    /// Whichever of the two requests comes later, its answer is shown.
    @Test(arguments: 0 ..< 12) func theShelfShowsIfItIsBeingFetchedAheadAsThePlayerTurnsToIt(after: Int) async {
        // Nor does it wait for an icon.
        player.pictures.hold()
        server.shelves.hold()
        let looking = Task { await game.live() }
        for _ in 0 ..< after { await Task.yield() }
        game.turn(to: .collection)
        for _ in 0 ..< 60 { await Task.yield() }
        looking.cancel()
        server.shelves.release()
        await player.wait("the shelf") { page.isThere }
        player.pictures.release()
    }

    /// A logo may take long, and the binders do without it until then.
    @Test func theShelfShowsBeforeItsPicturesAreThere() async {
        await game.refresh()
        player.pictures.hold()
        game.turn(to: .collection)
        await player.wait("the shelf") { page.isThere }
        #expect(player.pictures.isInUse && player.sketched.last?.contains { if case .spine = $0 { true } else { false } } == true)
        player.pictures.release()
    }

    /// Its new spine would be without its icon for a moment.
    @Test func aBinderThatChangesKeepsItsOldLookUntilThePicturesAreThere() async {
        await toShelf()
        func spines() -> [Art] { game.picture.collection?.binders.map(\.spine) ?? [] }
        let before = spines(), sketches = player.sketched.count
        server.symbol = "/images/new"
        player.pictures.hold()
        let asking = Task { await game.refresh() }
        await player.wait(1)
        #expect(spines() == before)
        player.pictures.release()
        await asking.value
        await player.wait(0.1)
        #expect(spines() != before && player.sketched.count == sketches)
    }

    @Test func aSetThatWasJustUnlockedStaysShutUntilItHasArrived() async {
        await toShelf()
        #expect(game.cover())
        server.unlockJungle()
        await game.refresh()
        await player.wait(0.5)
        #expect(page.buttons.first { $0.id == .spine("base2") }?.label == "Jungle. Coming soon")
        game.press(.spine("base2"))
        await player.wait(3)
        #expect(!page.canClose)
        game.uncover()
        game.turn(to: .store)
        await player.wait(6)
        game.turn(to: .collection)
        await player.wait()
        #expect(page.buttons.first { $0.id == .spine("base2") }?.label == "Open the Jungle binder. 0 of 64 cards")
    }

    @Test func newsPaintsOnlyThePageThatChanged() async {
        await toShelf()
        await open()
        await player.wait(1)
        let before = player.wanted.count
        server.owned["base1"]?.insert(10)
        await game.refresh()
        await player.wait(1)
        #expect(page.canClose && page.total?.owned == 20)
        func pages() -> [Art] { player.wanted.dropFirst(before).flatMap(\.self).filter { if case .page = $0 { true } else { false } } }
        #expect(pages().isEmpty, "the player had that card already")
        server.owned["base1"]?.insert(25)
        await game.refresh()
        await player.wait(1)
        #expect(pages().isEmpty, "that page is too far away to be painted")
        server.owned["base1"]?.remove(12)
        await game.refresh()
        await player.wait(1)
        #expect(pages().count == 1 && page.total?.owned == 20)
    }

    @Test func thePictureOfACardInTheOpenPackIsNotForgotten() async {
        await game.refresh()
        await player.wait(1)
        game.press(.pile("base1"))
        await player.wait("the cards") { game.isOpening }
        game.skip()
        await player.wait(1)
        game.close()
        game.turn(to: .collection)
        await player.wait("the shelf") { page.isThere }
        await player.wait()
        await open()
        game.press(.shelf)
        await player.wait()
        let forgotten = Set(player.forgotten.flatMap(\.self))
        #expect(!forgotten.isEmpty && forgotten.isDisjoint(with: makePack().cardArt))
    }
}

/// A tap on a notification.
@MainActor struct VisitTests {
    private let player = Player()
    private var game: GameModel { player.game }

    @Test(arguments: [Tabs.Kind.collection, .packs, .store]) func itLeadsToTheStoreFromEveryTab(tab: Tabs.Kind) async {
        await game.refresh()
        game.turn(to: tab)
        await player.wait()
        #expect(game.visitStore())
        await player.wait()
        #expect(game.tab == .store && !player.store.buttons.isEmpty)
    }

    @Test func itLeadsThereBeforeTheServerHasAnswered() async {
        #expect(game.visitStore() && game.tab == .store)
        await player.wait()
        #expect(!player.store.buttons.isEmpty)
    }

    @Test func itLeadsThereFromBehindTheSettings() async {
        await game.refresh()
        #expect(game.cover())
        #expect(game.visitStore() && !game.isCovered && game.tab == .store)
    }

    @Test func itLeavesTheBallAndAnOpeningAlone() async {
        await game.refresh()
        await player.wait()
        game.press(.pile("base1"))
        #expect(game.isBusy)
        let refusals = game.refusals
        #expect(!game.visitStore() && game.tab == .packs && game.refusals == refusals)
        await player.wait("the cards") { game.isOpening }
        #expect(!game.visitStore() && game.isOpening)
        await player.wait(3)
        #expect(game.isOpening && game.tab == .packs)
    }
}
