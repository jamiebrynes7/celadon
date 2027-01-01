/// What the server said of the collection: the sets, and what is in the binders that open, by the set's ID.
public struct Shelf: Codable, Hashable, Sendable {
    public var collection: CollectionInfo, binders: [String: BinderInfo]

    public init(collection: CollectionInfo, binders: [String: BinderInfo] = [:]) {
        self.collection = collection
        self.binders = binders
    }
}

/// What this phone knows of the player's game, which every tab shows its part of.
struct Known: Equatable {
    var home: HomeInfo
    /// The server wasn't asked for it yet, or didn't answer.
    var shelf: Shelf?
}
