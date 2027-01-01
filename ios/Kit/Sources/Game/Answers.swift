// What the server answers, as in internal/http. An image's path is missing until the server has downloaded it. The Go tests
// write an example of each answer, which AnswersTests reads. Fields that this version doesn't know are ignored.
// A field that the server gains from now on has to be optional here, because people update their servers later than their phones.

/// The server may know rarities that this version doesn't.
public struct Rarity: RawRepresentable, Codable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
}

public struct SetInfo: Codable, Hashable, Sendable {
    public var id: String, name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct WrapperInfo: Codable, Hashable, Sendable {
    public var id: String, name: String
    /// Such as #2f6a5c.
    public var tint: String
    public var front: String?, back: String?

    public init(id: String, name: String, tint: String, front: String? = nil, back: String? = nil) {
        self.id = id
        self.name = name
        self.tint = tint
        self.front = front
        self.back = back
    }
}

public struct CardInfo: Codable, Hashable, Sendable {
    public var id: String, number: String, name: String, rarity: Rarity, type: String
    public var image: String?, small: String?
    /// Where the foil shows. Only holos have one.
    public var mask: String?
    /// The player didn't have it before this pack.
    public var isNew: Bool
    /// What it gives as a duplicate, once the pack is finished. 0 for a new card.
    public var coins: Int

    public init(id: String, number: String, name: String, rarity: Rarity, type: String, image: String? = nil, small: String? = nil, mask: String? = nil, isNew: Bool, coins: Int) {
        self.id = id
        self.number = number
        self.name = name
        self.rarity = rarity
        self.type = type
        self.image = image
        self.small = small
        self.mask = mask
        self.isNew = isNew
        self.coins = coins
    }

    public var isHolo: Bool { mask != nil }
    var mark: Page.Mark { isNew ? .new : .coins(coins) }
}

/// An opened pack. seen is how many of its cards were turned over.
public struct OpenedPack: Codable, Hashable, Sendable {
    public var id: Int, set: SetInfo, foil: String, cardBack: String?, wrapper: WrapperInfo
    public var cards: [CardInfo], seen: Int, finished: Bool

    public init(id: Int, set: SetInfo, foil: String, cardBack: String? = nil, wrapper: WrapperInfo, cards: [CardInfo], seen: Int = 0, finished: Bool = false) {
        self.id = id
        self.set = set
        self.foil = foil
        self.cardBack = cardBack
        self.wrapper = wrapper
        self.cards = cards
        self.seen = seen
        self.finished = finished
    }

    /// What its duplicates give together.
    public var coins: Int { cards.reduce(0) { $0 + $1.coins } }
}

/// A pack from the store that is still closed.
public struct WaitingPack: Codable, Hashable, Identifiable, Sendable {
    public var id: Int, set: SetInfo, wrapper: WrapperInfo
    /// It is the first one of its set, which came when that was unlocked.
    public var isGift: Bool

    public init(id: Int, set: SetInfo, wrapper: WrapperInfo, isGift: Bool = false) {
        self.id = id
        self.set = set
        self.wrapper = wrapper
        self.isGift = isGift
    }
}

public struct HalfOpenPack: Codable, Hashable, Identifiable, Sendable {
    public var id: Int, set: SetInfo, wrapper: WrapperInfo, cardBack: String?, cards: Int, seen: Int

    public init(id: Int, set: SetInfo, wrapper: WrapperInfo, cardBack: String? = nil, cards: Int, seen: Int) {
        self.id = id
        self.set = set
        self.wrapper = wrapper
        self.cardBack = cardBack
        self.cards = cards
        self.seen = seen
    }
}

/// How far the player is with a set. Only the server counts that.
public struct SetProgress: Codable, Hashable, Sendable {
    public var set: SetInfo, seen: Int, needed: Int

    public init(set: SetInfo, seen: Int, needed: Int) {
        self.set = set
        self.seen = seen
        self.needed = needed
    }
}

/// An unlocked set's peg in the store, with the pack in front.
public struct Lane: Codable, Hashable, Sendable {
    public var set: SetInfo
    /// The server always has one. It is missing right after a purchase, until the server says which pack comes next.
    public var wrapper: WrapperInfo?
    /// The last purchase from this lane, which tells whether its front pack is still the same one.
    public var lastPurchase: Int

    public init(set: SetInfo, wrapper: WrapperInfo? = nil, lastPurchase: Int) {
        self.set = set
        self.wrapper = wrapper
        self.lastPurchase = lastPurchase
    }
}

public struct StoreInfo: Codable, Hashable, Sendable {
    /// The number to take the next pack with.
    public var nextPurchase: Int
    /// What a pack costs without a ticket.
    public var coinPrice: Int
    public var lanes: [Lane]

    public init(nextPurchase: Int, coinPrice: Int, lanes: [Lane]) {
        self.nextPurchase = nextPurchase
        self.coinPrice = coinPrice
        self.lanes = lanes
    }
}

/// How reading Todoist is going.
public struct Sync: Codable, Hashable, Sendable {
    /// Missing until the first time.
    public var syncedAt: Int?
    /// It has stopped working.
    public var isStale: Bool
}

/// What the player has, and what the store has. Times are the server's, in Unix milliseconds.
public struct HomeInfo: Codable, Hashable, Sendable {
    public var now: Int, nextTicketAt: Int
    /// Both have the oldest first.
    public var waiting: [WaitingPack], halfOpen: [HalfOpenPack]
    public var tickets: Int, coins: Int
    public var store: StoreInfo
    /// Every set the server has, in the order that they unlock.
    public var sets: [SetProgress]
    /// Missing if the server doesn't read Todoist.
    public var sync: Sync?

    public init(now: Int = 0, nextTicketAt: Int = 0, waiting: [WaitingPack] = [], halfOpen: [HalfOpenPack] = [], tickets: Int = 0, coins: Int = 0, store: StoreInfo, sets: [SetProgress] = [], sync: Sync? = nil) {
        self.now = now
        self.nextTicketAt = nextTicketAt
        self.waiting = waiting
        self.halfOpen = halfOpen
        self.tickets = tickets
        self.coins = coins
        self.store = store
        self.sets = sets
        self.sync = sync
    }
}

/// A set that the server knows, in the collection.
public struct ShelvedSet: Codable, Hashable, Sendable {
    public var id: String, name: String
    /// How many cards the set has, and how many of them the player has.
    public var cards: Int, owned: Int
    /// Whether the player may look into its binder.
    public var canOpen: Bool
    /// That of its binder.
    public var colour: String
    public var logo: String?
}

public struct CollectionInfo: Codable, Hashable, Sendable {
    public var sets: [ShelvedSet]
    /// The sets' icons by the set's ID, also for sets that the server doesn't know yet.
    public var symbols: [String: String]
}

/// What only a card that the player has seen tells.
public struct OwnedCard: Codable, Hashable, Sendable {
    public var id: String, type: String
    public var image: String?, small: String?, mask: String?
    /// How often it was pulled.
    public var count: Int
    /// The day of the first time, as yyyy-mm-dd.
    public var firstOn: String
    /// The first one was in the pack that was finished last.
    public var isNew: Bool
}

/// A card's place in the binder, which is empty without owned.
public struct Pocket: Codable, Hashable, Sendable {
    public var number: String, name: String, rarity: Rarity, owned: OwnedCard?
}

public struct BinderInfo: Codable, Hashable, Sendable {
    public var set: SetInfo, foil: String, cardBack: String?
    /// One for each of its cards, in the order of their numbers.
    public var pockets: [Pocket]
}

/// What the server sends notifications to. Each is missing if it sends none that way.
public struct NotificationKey: Codable, Hashable, Sendable {
    /// What browsers subscribe with.
    public var publicKey: String?
    public var sendsToApp: Bool?
}

/// What the push service made of a test message. reason is its word for why it didn't take it.
public struct TestOutcome: Codable, Hashable, Sendable {
    public var isTaken: Bool, reason: String?
    public init(isTaken: Bool, reason: String? = nil) {
        self.isTaken = isTaken
        self.reason = reason
    }
}

/// Why the server refused.
public struct Refusal: Codable, Hashable, Sendable {
    public var error: String
}
