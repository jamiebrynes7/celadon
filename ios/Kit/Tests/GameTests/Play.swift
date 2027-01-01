import Drawing
@testable import Game

/// A pack of 11 cards: the last a holo, the first new, the others duplicates that give 2 coins each.
func makePack(seen: Int = 0, cards: [CardInfo]? = nil) -> OpenedPack {
    OpenedPack(
        id: 1, set: .init(id: "base1", name: "Base Set"), foil: "starlight", cardBack: "/images/back",
        wrapper: .init(id: "charizard", name: "Charizard", tint: "#4a4fb0", front: "/images/front", back: "/images/rear"),
        cards: cards ?? (0 ..< 11).map { card($0, isNew: $0 == 0, isHolo: $0 == 10) }, seen: seen
    )
}

func card(_ i: Int, isNew: Bool = false, isHolo: Bool = false, type: String = "Fire") -> CardInfo {
    CardInfo(id: "base1-\(i)", number: "\(i)", name: "Card \(i)", rarity: .init(rawValue: isHolo ? "Rare Holo" : "Common"), type: type,
             image: "/images/\(i)", mask: isHolo ? "/masks/\(i)" : nil, isNew: isNew, coins: isNew ? 0 : 2)
}

extension OpenedPack {
    /// As it lies on the table before the ball gets it.
    var home: HomeInfo {
        .init(
            waiting: seen == 0 ? [.init(id: id, set: set, wrapper: wrapper)] : [],
            halfOpen: seen == 0 ? [] : [.init(id: id, set: set, wrapper: wrapper, cardBack: cardBack, cards: cards.count, seen: seen)],
            store: .init(nextPurchase: 1, coinPrice: 60, lanes: [])
        )
    }
}

/// Plays on the tabs as a player would, without a screen, a clock or a server.
class Table {
    private(set) var tab: Tabs!
    private(set) var took = 0, chosen: [Session.Choice] = [], letOut = 0, seen: [Int] = [], finishes = 0, arrived: [String] = [], feels: [Feel] = []
    private(set) var time: Double = 0
    var dt: Double = 1 / 60

    init(_ home: HomeInfo, missing: Set<Art> = [], view: Viewport = Viewport(bottom: 83), isCalm: Bool = false, seed: UInt64 = 1) {
        tab = Tabs(view: view, seed: seed, isCalm: isCalm, listener: .init(
            took: { [unowned self] in took += 1 }, chose: { [unowned self] in chosen.append($0) }, letOut: { [unowned self] in letOut += 1 },
            seen: { [unowned self] in seen.append($0) }, finished: { [unowned self] in finishes += 1 },
            arrived: { [unowned self] in arrived.append($1 ? $0 : "not \($0)") }, felt: { [unowned self] in feels.append($0) }, told: { _ in }
        ))
        tab.show(home, without: missing)
        wait(2)
    }

    /// The words and buttons of the opening, which are none while the table is there.
    var page: Page { if case let .opening(page) = tab.screen { page } else { Page() } }
    var table: TablePage { if case let .table(page) = tab.screen { page } else { TablePage() } }

    var store: StorePage { if case let .store(page) = tab.screen { page } else { StorePage() } }

    func step() {
        time += dt
        tab.step(Float(dt))
    }

    func wait(_ seconds: Double) { for _ in 0 ..< Int((seconds / dt).rounded()) { step() } }

    func down(_ x: Float, _ y: Float) { tab.down(Touch(x: x, y: y, t: time)) }
    func up(_ x: Float, _ y: Float, isCancelled: Bool = false) { tab.up(Touch(x: x, y: y, t: time), isCancelled: isCancelled) }

    /// Drags from one point to another, and holds still there.
    func drag(_ from: SIMD2<Float>, _ to: SIMD2<Float>, seconds: Double = 0.4) {
        down(from.x, from.y)
        let steps = Int(seconds / dt)
        for i in 1 ... steps {
            let p = from + (to - from) * Float(i) / Float(steps)
            tab.move(Touch(x: p.x, y: p.y, t: time))
            step()
        }
        wait(0.3)
    }

    func tap(_ x: Float = 201, _ y: Float = 420) {
        down(x, y)
        tab.up(Touch(x: x, y: y, t: time + 0.05))
    }
}

/// Plays an opening, from the moment that the ball has burst.
final class Play: Table {
    /// Looks at every frame.
    var watch: (Play) -> Void = { _ in }

    init(_ pack: OpenedPack = makePack(), missing: Set<Art> = [], isLoaded: Bool = true, isCalm: Bool = false, seed: UInt64 = 1) {
        super.init(pack.home, missing: missing, isCalm: isCalm, seed: seed)
        tab.press(table.buttons[0].id)
        tab.answer(pack, without: missing)
        if isLoaded { tab.load(pack.id) }
        while !tab.isOpening { step() }
    }

    override func step() {
        super.step()
        watch(self)
    }

    /// Waits until something is so, or for 20 seconds.
    @discardableResult
    func wait(until isSo: (Play) -> Bool) -> Bool {
        let end = time + 20
        while !isSo(self), time < end { step() }
        return isSo(self)
    }

    func flick(_ direction: Float = 1) {
        down(201, 420)
        for i in 1 ... 6 { tab.move(Touch(x: 201 + direction * 25 * Float(i), y: 420, t: time + Double(i) * 0.016)) }
        tab.up(Touch(x: 201 + direction * 150, y: 420, t: time + 0.1))
    }

    /// To where the cards are in the player's hand.
    func toStack() { wait { !$0.page.buttons.isEmpty } }

    /// Turns over and puts away cards until the last one is on top.
    func toLast() {
        toStack()
        while !page.buttons[0].label.contains("Last card") {
            tap()
            wait(0.6)
            flick()
            wait(0.4)
        }
    }

    func toSummary() {
        toLast()
        tap()
        wait(4)
        tap()
        wait(2)
    }
}
