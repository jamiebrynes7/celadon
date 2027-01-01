import simd

/// The words and buttons around what is drawn. The app shows them with SwiftUI.
public struct Page: Equatable, Sendable {
    /// Under the title: that a card is new, or what it gives.
    public enum Mark: Equatable, Sendable {
        case new, coins(Int)

        /// For VoiceOver.
        public var words: String {
            switch self {
            case .new: "new"
            case .coins(1): "1 coin"
            case let .coins(coins): "\(coins) coins"
            }
        }
    }

    /// What a duplicate gave, on its card in the summary. The place is its middle on the screen, in points.
    public struct Value: Equatable, Identifiable, Sendable {
        public var id: Int, coins: Int, place: SIMD2<Float>, size: Float
    }

    /// A button that nobody sees over something that is drawn, for VoiceOver and for scenes. Fingers touch the drawing itself.
    public struct Button: Equatable, Identifiable, Sendable {
        public enum Target: Hashable, Sendable {
            /// The card on top of the stack, or the one that is held up.
            case top
            /// One of the summary, by its index.
            case card(Int)
            /// The pack on top of a set's pile, by the set's ID, or a half-open one by its own.
            case pile(String), halfOpen(Int)
            /// What hangs on a set's peg in the store, by the set's ID, or the pack that was taken off it to look at.
            case peg(String), near
            /// A binder on the shelf, by the set's ID, and the way back to the shelf once it's open.
            case spine(String), shelf
            /// A card in the open binder, by its place among all of them, and the one that is held up. A page on or back is 1 or -1.
            case pocket(Int), held, turn(Int)
        }
        public var id: Target, label: String
        /// Its middle and its size on the screen, in points.
        public var place: SIMD2<Float>, size: SIMD2<Float>
        /// Pressing it does something. Otherwise it is only there to be read.
        public var isOn = true
    }

    public var title = "", mark: Mark?, hint = ""
    /// What the pack gave in all, once every card shows its face.
    public var earned: Int?
    public var values: [Value] = []
    public var buttons: [Button] = []
    /// The player may go to the summary, or back to the packs. While the summary waits for its pictures, only the packs are left.
    public var canSkip = false, canLeave = false
    /// The summary is there, so there is nothing left but to leave.
    public var isDone = false

    public init() {}
}

/// The words and buttons around the table.
public struct TablePage: Equatable, Sendable {
    /// The number and the name that go with a pile. The place is the middle of its pack on the screen, in points.
    public struct Pile: Equatable, Identifiable, Sendable {
        public var id: String, name: String, count: Int
        public var place: SIMD2<Float>, size: SIMD2<Float>
    }
    /// What is left of the half-open packs, below them.
    public struct Label: Equatable, Sendable { public var words: String, place: SIMD2<Float> }
    /// The place of the first pile, where there is none.
    public struct Gap: Equatable, Sendable { public var place: SIMD2<Float>, size: SIMD2<Float> }

    public var hint = ""
    public var piles: [Pile] = [], halfOpen: Label?, empty: Gap?
    /// Fingers take the packs themselves.
    public var buttons: [Page.Button] = []
    /// How far the words have gone dark with the table, from 0 to 1.
    public var gloom: Float = 0

    public init() {}
}

/// The words and buttons around the store's wall.
public struct StorePage: Equatable, Sendable {
    /// Tells that a set was unlocked.
    public struct Banner: Equatable, Sendable { public var title: String, words: String }
    /// The ways to pay for the pack that is near. One that the player can't afford shows as such.
    public struct Offer: Equatable, Sendable {
        /// In coins. The other way is a ticket.
        public var price: Int
        public var takesTicket: Bool, takesCoins: Bool
    }

    /// It takes the place of the countdown to the next ticket, and so does the banner.
    public var hint = "", banner: Banner?
    public var offer: Offer?
    /// Fingers take the packs themselves.
    public var buttons: [Page.Button] = []

    public init() {}
}
