import Drawing

/// The cards of one pack (web/src/opening/hand.ts).
final class Hand {
    /// The middle of a card that is held up, or of the pack.
    static let height: Float = 0.35

    var cards: [Card]
    let foil: Foil.Pattern
    /// How many cards, from the first, have left the stack.
    var gone: Int
    /// Every card has its picture, or a stand-in for good.
    private(set) var isLoaded = false

    var last: Int { cards.count - 1 }

    init(_ opened: OpenedPack, back: Art, view: Viewport) {
        cards = opened.cards.map { Card($0, back: back) }
        foil = Foil.Pattern(named: opened.foil)
        gone = min(opened.seen, opened.cards.count)
        // The summary brings the cards that were seen before in from the sides.
        for i in 0 ..< gone { cards[i].pose.position = [(i % 2 == 1 ? 1 : -1) * view.w, Hand.height, 0] }
    }

    func load(without missing: Set<Art>) {
        for i in cards.indices { cards[i].load(pattern: foil, without: missing) }
        isLoaded = true
    }

    /// Sends the cards that are out off the bottom of the screen.
    func clear(_ view: Viewport) {
        for i in cards.indices {
            cards[i].to.position = [cards[i].pose.position.x * 1.2, -view.h, 0]
            cards[i].to.rotation.z = (i % 2 == 1 ? 1 : -1) * 0.3
            cards[i].rate = 4.5
        }
    }

    func step(_ dt: Float) {
        for i in cards.indices where cards[i].isVisible { cards[i].step(dt) }
    }
}
