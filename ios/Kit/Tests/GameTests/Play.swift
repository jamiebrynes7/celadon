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

/// Base Set of 102 cards and Jungle of 64, of which the player has those at these places. Each tenth card from the first is a holo.
func makeShelf(owned: [String: Set<Int>] = ["base1": Set(0 ..< 20)], hasJungle: Bool = false, newest: Int? = nil) -> Shelf {
    func pocket(_ set: String, _ i: Int) -> Pocket {
        let isHolo = i % 10 == 0, id = "\(set)-\(i + 1)"
        return Pocket(
            number: "\(i + 1)", name: "\(set) \(i + 1)", rarity: .init(rawValue: isHolo ? "Rare Holo" : "Common"),
            owned: owned[set]?.contains(i) == true ? .init(
                id: id, type: "Fire", image: "/images/\(id)", small: "/images/\(id)-small", mask: isHolo ? "/masks/\(id)" : nil,
                count: 1 + i % 3, firstOn: "2026-12-01", isNew: i == newest
            ) : nil
        )
    }
    let sets = [("base1", "Base Set", 102, true), ("base2", "Jungle", 64, hasJungle)]
    return Shelf(
        collection: .init(sets: sets.map { id, name, cards, canOpen in
            .init(id: id, name: name, cards: cards, owned: owned[id]?.count ?? 0, canOpen: canOpen, colour: "#2b4fa8", logo: id == "base1" ? "/images/logo" : nil)
        }, symbols: ["base2": "/images/base2-symbol", "base5": "/images/base5-symbol"]),
        binders: Dictionary(uniqueKeysWithValues: sets.filter(\.3).map { id, name, cards, _ in
            (id, BinderInfo(set: .init(id: id, name: name), foil: "starlight", cardBack: "/images/back", pockets: (0 ..< cards).map { pocket(id, $0) }))
        })
    )
}

/// Plays on the tabs as a player would, without a screen, a clock or a server.
class Table {
    private(set) var tab: Tabs!
    private(set) var took = 0, chosen: [Session.Choice] = [], letOut = 0, seen: [Int] = [], finishes = 0, arrived: [String] = [], feels: [Feel] = []
    private(set) var told: [String] = [], forgotten: [Set<Art>] = []
    /// The pictures that were asked for and didn't come yet, while they are held back.
    private(set) var asked: [(art: Set<Art>, done: (Set<Art>) -> Void)] = []
    var holdsPictures = false
    /// Those that can't be had.
    var lost: Set<Art> = []
    private(set) var time: Double = 0
    var dt: Double = 1 / 60

    init(_ home: HomeInfo, missing: Set<Art> = [], view: Viewport = Viewport(bottom: 83), isCalm: Bool = false, seed: UInt64 = 1, lastPages: LastPages = LastPages()) {
        tab = Tabs(view: view, seed: seed, isCalm: isCalm, lastPages: lastPages, listener: .init(
            took: { [unowned self] in took += 1 }, chose: { [unowned self] in chosen.append($0) }, letOut: { [unowned self] in letOut += 1 },
            seen: { [unowned self] in seen.append($0) }, finished: { [unowned self] in finishes += 1 },
            arrived: { [unowned self] in arrived.append($1 ? $0 : "not \($0)") }, felt: { [unowned self] in feels.append($0) }, told: { [unowned self] in told.append($0) },
            wanted: { [unowned self] in
                asked.append(($0, $1))
                if !holdsPictures { deliver() }
            }, forgot: { [unowned self] in forgotten.append($0) }
        ))
        tab.show(home, without: missing)
        wait(2)
    }

    /// The pictures that were asked for are there now, but for the lost ones.
    func deliver() {
        let came = asked
        asked = []
        for (art, done) in came { done(art.intersection(lost)) }
    }

    /// The words and buttons of the opening, which are none while the table is there.
    var page: Page { if case let .opening(page) = tab.screen { page } else { Page() } }
    var table: TablePage { if case let .table(page) = tab.screen { page } else { TablePage() } }

    var store: StorePage { if case let .store(page) = tab.screen { page } else { StorePage() } }

    // MARK: The collection

    var collection: CollectionPage { if case let .collection(page) = tab.screen { page } else { CollectionPage() } }
    /// The binder that is off the shelf, which is drawn last.
    var binder: Picture.Collection.Binder? { tab.picture.collection?.binders.last { $0.opened > 0 } }
    var pages: [Picture.Collection.Page]? { binder?.pages }
    /// The page that shows, from 0, by the cards that can be had from it.
    var openPage: Int? { collection.buttons.lazy.compactMap { if case let .pocket(i) = $0.id { i / 9 } else { nil } }.first }
    func label(_ target: Page.Button.Target) -> String? { collection.buttons.first { $0.id == target }?.label }

    func toShelf(_ shelf: Shelf = makeShelf()) {
        tab.turn(to: .collection)
        show(shelf)
        wait(2)
    }
    /// As news from the server.
    func show(_ shelf: Shelf) { tab.show(makePack().home, shelf) }
    func openBinder(_ shelf: Shelf = makeShelf(), set: String = "base1") {
        toShelf(shelf)
        tab.press(.spine(set))
        wait(4)
    }

    func step() {
        time += dt
        tab.step(Float(dt))
    }

    func wait(_ seconds: Double) { for _ in 0 ..< Int((seconds / dt).rounded()) { step() } }

    func down(_ x: Float, _ y: Float) { tab.down(Touch(x: x, y: y, t: time)) }
    func move(_ x: Float, _ y: Float) { tab.move(Touch(x: x, y: y, t: time)) }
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
