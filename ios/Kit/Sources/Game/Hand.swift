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

    /// Sends the cards that are out off the bottom of the screen, each at a distance of its own and over all that is there: in one
    /// plane they would flicker where they overlap. The web game has them in one.
    func clear(_ view: Viewport) {
        let eye = SIMD3<Float>(0, Viewport.middle, view.distance)
        for (rank, i) in cards.indices.sorted(by: { cards[$0].pose.position.z < cards[$1].pose.position.z }).enumerated() {
            let before = cards[i].pose, z = max(before.position.z, 1.5 + 0.15 * Float(rank))
            // Nearer to the eye and smaller by as much, it looks the same.
            let part = (eye.z - z) / (eye.z - before.position.z)
            cards[i].pose.position = eye + (before.position - eye) * part
            cards[i].pose.scale *= part
            cards[i].to = Pose(position: [before.position.x * 1.2, -view.h, z], rotation: [0, 0, (i % 2 == 1 ? 1 : -1) * 0.3], scale: cards[i].to.scale * part)
            cards[i].rate = 4.5
        }
    }

    func step(_ dt: Float) {
        for i in cards.indices where cards[i].isVisible { cards[i].step(dt) }
    }
}
