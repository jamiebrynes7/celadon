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

/// Plays an opening as a player would, without a screen or a clock.
final class Play {
    private(set) var opening: Opening!
    private(set) var seen: [Int] = [], finishes = 0, feels: [Feel] = []
    private(set) var time: Double = 0
    var dt: Double = 1 / 60
    /// Looks at every frame.
    var watch: (Play) -> Void = { _ in }

    init(_ pack: OpenedPack = makePack(), missing: Set<Art> = [], isLoaded: Bool = true, isCalm: Bool = false, seed: UInt64 = 1) {
        opening = Opening(pack, missing: missing, view: Viewport(), seed: seed, isCalm: isCalm, listener: .init(
            seen: { [unowned self] in seen.append($0) }, finished: { [unowned self] in finishes += 1 }, felt: { [unowned self] in feels.append($0) }
        ))
        if isLoaded { opening.load() }
    }

    var page: Page { opening.page }

    func wait(_ seconds: Double) {
        for _ in 0 ..< Int((seconds / dt).rounded()) {
            time += dt
            opening.step(Float(dt))
            watch(self)
        }
    }

    /// Waits until something is so, or for 20 seconds.
    @discardableResult
    func wait(until isSo: (Play) -> Bool) -> Bool {
        let end = time + 20
        while !isSo(self), time < end { wait(dt) }
        return isSo(self)
    }

    func tap(_ x: Float = 201, _ y: Float = 420) {
        opening.down(Touch(x: x, y: y, t: time))
        opening.up(Touch(x: x, y: y, t: time + 0.05))
    }

    func flick(_ direction: Float = 1) {
        opening.down(Touch(x: 201, y: 420, t: time))
        for i in 1 ... 6 { opening.move(Touch(x: 201 + direction * 25 * Float(i), y: 420, t: time + Double(i) * 0.016)) }
        opening.up(Touch(x: 201 + direction * 150, y: 420, t: time + 0.1))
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
