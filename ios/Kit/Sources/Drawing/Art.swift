/// What is printed on something. The renderer has a texture for each, once it was given the picture or has drawn the stand-in.
public enum Art: Hashable, Sendable {
    /// A picture of the server, by its path.
    case image(String)
    /// Where a card's foil shows, by its path on the server. It holds numbers rather than colours.
    case mask(String)

    // Stand-ins for pictures that the server doesn't have yet. Colours are such as 0x2f6a5c.
    case plainCard(name: String, number: String, colour: UInt32)
    case plainWrapper(set: String, name: String, colour: UInt32, isBack: Bool)
    case plainBack

    // What the store has signs for.
    /// The price tag of a set.
    case tag(set: String, TagLabel)
    /// The hanger of a set that is still to come, in its colour.
    case hangerFront(HangerColour)
    /// What opens that set: the cards of the one before, and for the next set how many of them are there.
    case hangerBack(before: String, CardsSeen?)

    /// The path to fetch it from, unless the app draws it by itself.
    public var path: String? {
        switch self {
        case let .image(path), let .mask(path): path
        default: nil
        }
    }
}

/// The hangers' colours, which take turns.
public enum HangerColour: Int, CaseIterable, Sendable { case red, yellow, blue, purple }

/// How many of the cards that open the next set the player has.
public struct CardsSeen: Hashable, Sendable {
    public var seen: Int, needed: Int

    public init(seen: Int, needed: Int) {
        self.seen = seen
        self.needed = needed
    }
}

/// What a tag says below the set's name.
public enum TagLabel: Hashable, Sendable {
    /// The price in coins, beside that in tickets.
    case price(Int)
    case gift, coming
}

/// How a card's foil shines, and where.
public struct Foil: Equatable, Sendable {
    public enum Pattern: String, Sendable {
        case starlight

        /// One that this version doesn't know shines like Base Set's.
        public init(named name: String) { self = Pattern(rawValue: name) ?? .starlight }
    }
    public var pattern: Pattern, mask: Art

    public init(pattern: Pattern, mask: Art) {
        self.pattern = pattern
        self.mask = mask
    }
}
