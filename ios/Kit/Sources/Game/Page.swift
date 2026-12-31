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
        }
        public var id: Target, label: String
        /// Its middle and its size on the screen, in points.
        public var place: SIMD2<Float>, size: SIMD2<Float>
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
