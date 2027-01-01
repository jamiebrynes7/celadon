import simd

public extension Picture {
    /// The collection: a bookcase with a binder per set, and one of them off the shelf. All else is drawn over it.
    struct Collection: Sendable {
        /// The model is where the bookcase stands. Everything on it is in world units.
        public struct Bookcase: Equatable, Sendable {
            public var model: float4x4, size: SIMD2<Float>
            /// The top of each board, how high a binder is, and the distance between two.
            public var boards: [Float], tall: Float, pitch: Float

            public init(model: float4x4, size: SIMD2<Float>, boards: [Float], tall: Float, pitch: Float) {
                self.model = model
                self.size = size
                self.boards = boards
                self.tall = tall
                self.pitch = pitch
            }
        }

        public struct Page: Sendable {
            public var curve: PageCurve
            /// How far it is above the page on top.
            public var lift: Float
            /// How far to the right the shadow of a turning page reaches on it, and how strong that is.
            public var cast: SIMD2<Float>
            /// Without one there is only the page's backing. ready is how much of it is there.
            public var art: Art?, ready: Float
            /// The pockets whose card is out of them, from the first.
            public var out: Set<Int>
            public var showsFront: Bool, showsBack: Bool

            public init(curve: PageCurve, lift: Float = 0, cast: SIMD2<Float> = .zero, art: Art? = nil, ready: Float = 1, out: Set<Int> = [], showsFront: Bool = true, showsBack: Bool = false) {
                self.curve = curve
                self.lift = lift
                self.cast = cast
                self.art = art
                self.ready = ready
                self.out = out
                self.showsFront = showsFront
                self.showsBack = showsBack
            }
        }

        /// An arrow in the cover that turns a page. shown is how much of it is there.
        public struct Arrow: Equatable, Sendable {
            public var place: SIMD2<Float>, pointsRight: Bool, shown: Float

            public init(place: SIMD2<Float>, pointsRight: Bool, shown: Float) {
                self.place = place
                self.pointsRight = pointsRight
                self.shown = shown
            }
        }

        public struct Binder: Sendable {
            public var model: float4x4
            /// Such as 0x2f6a5c.
            public var colour: UInt32, spine: Art, cover: Art?
            /// From 0, closed, to 1, flat open.
            public var opened: Float
            /// How far the middle of the pages is above that of the covers.
            public var raise: Float = 0
            public var pages: [Page] = [], foil = Foil.Pattern.starlight, arrows: [Arrow] = []
            /// The binder itself only leans a little, so the light on its pages makes up for it.
            public var lean: SIMD2<Float> = .zero

            public init(model: float4x4, colour: UInt32, spine: Art, cover: Art?, opened: Float = 0) {
                self.model = model
                self.colour = colour
                self.spine = spine
                self.cover = cover
                self.opened = opened
            }
        }

        /// Darkens all that is behind it. The model is its middle.
        public struct Veil: Equatable, Sendable {
            public var model: float4x4, dark: Float

            public init(model: float4x4, dark: Float) {
                self.model = model
                self.dark = dark
            }
        }

        public var bookcase: Bookcase, binders: [Binder] = []
        /// The middles of the ticks over complete binders, in the size of those.
        public var ticks: [float4x4] = []
        /// Behind the open binder, and behind a card that is held up.
        public var shade: Veil?, veil: Veil?
        /// On their way out of their pockets, held up, or on their way back.
        public var cards: [Card] = []

        public init(bookcase: Bookcase) { self.bookcase = bookcase }
    }
}
