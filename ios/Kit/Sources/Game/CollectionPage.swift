import Drawing
import simd

/// How many of a set's cards the player has.
public struct Tally: Equatable, Sendable {
    public var owned: Int, cards: Int
    public var isComplete: Bool { owned == cards }
    /// From 0 to 1.
    public var part: Double { Double(owned) / Double(max(1, cards)) }
}

/// The words and buttons around the shelf, the open binder and a card that is held up.
public struct CollectionPage: Equatable, Sendable {
    /// How many cards of a set the player has, over its binder on the shelf. The place is the middle of its lower edge, in points.
    public struct Count: Equatable, Identifiable, Sendable {
        public var id: String, tally: Tally
        public var place: SIMD2<Float>, width: Float
    }
    /// What goes with the card that is held up.
    public struct Held: Equatable, Sendable {
        public var name: String, rarity: String, mark: RarityMark?, number: String, pulls: String
    }

    /// The server has told what is on the shelf.
    public var isThere = false
    /// The total is that of the binder that is open.
    public var counts: [Count] = [], total: Tally?, held: Held?
    /// Fingers take the binders, the arrows and the cards themselves.
    public var buttons: [Page.Button] = []
    /// A binder is open, which the player may put back.
    public var canClose = false

    public init() {}
}
