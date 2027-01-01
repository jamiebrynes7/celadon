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

    // What the collection paints, from the server's own pictures. Those of a logo and an icon are given by their paths.
    /// The back of a binder. One that can't be opened is grey.
    case spine(name: String, symbol: String?, isOn: Bool)
    case cover(name: String, logo: String?, symbol: String?)
    /// The inside of a cover, an arrow in it that points to the right, and what stands over a complete binder.
    case lining, arrow, tick
    /// A page of a binder, along with where the foil of its cards shows.
    case page(Sheet)

    /// The path to fetch it from, unless the app draws it by itself.
    public var path: String? {
        switch self {
        case let .image(path), let .mask(path): path
        default: nil
        }
    }

    /// It is painted from pictures of the server, or in place of one, and so large that no frame may wait for it.
    public var isPaintedAhead: Bool {
        switch self {
        case .spine, .cover, .page: true
        default: false
        }
    }

    /// The server's pictures that this one is painted from.
    public var parts: Set<Art> {
        func images(_ paths: String?...) -> Set<Art> { Set(paths.compactMap { $0.map(Art.image) }) }
        switch self {
        case let .spine(_, symbol, _): return images(symbol)
        case let .cover(_, logo, symbol): return images(logo, symbol)
        case let .page(sheet): return Set(sheet.pockets.compactMap(\.card).flatMap { [$0.picture.map(Art.image), $0.mask.map(Art.mask)].compactMap(\.self) })
        default: return []
        }
    }
}

/// What is printed in the pockets of a binder's page, and nothing else, so that a page is only painted again if it looks different.
public struct Sheet: Hashable, Sendable {
    public struct Pocket: Hashable, Sendable {
        public var number: String, name: String, mark: RarityMark?
        /// Missing for a card that the player doesn't have.
        public var card: Card?

        public init(number: String, name: String, mark: RarityMark?, card: Card? = nil) {
            self.number = number
            self.name = name
            self.mark = mark
            self.card = card
        }
    }

    public struct Card: Hashable, Sendable {
        /// The paths of its picture and its mask. The colour is for the stand-in, if there is no picture.
        public var picture: String?, mask: String?, colour: UInt32
        /// It has a golden edge.
        public var isNew: Bool

        public init(picture: String?, mask: String?, colour: UInt32, isNew: Bool) {
            self.picture = picture
            self.mask = mask
            self.colour = colour
            self.isNew = isNew
        }
    }

    public var pockets: [Pocket]

    public init(_ pockets: [Pocket]) { self.pockets = pockets }
}

/// The signs that are printed on the cards for their rarity. The cards don't tell holos from other rares.
public enum RarityMark: Hashable, Sendable { case circle, diamond, star, shiny, bolt }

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
