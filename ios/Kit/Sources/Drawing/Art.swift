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

    /// The path to fetch it from, unless it is a stand-in.
    public var path: String? {
        switch self {
        case let .image(path), let .mask(path): path
        default: nil
        }
    }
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
