import simd

/// The size of a sealed wrapper and of a card, in world units.
public enum Size {
    public static let packW: Float = 7, packH: Float = 11.6
    public static let cardW: Float = 6.3, cardH: Float = 8.8, cardT: Float = 0.05
    public static let cardRadius: Float = 0.3
    /// How far each half of the ball slides away when it opens, for a ball with a radius of 1.
    public static let travel: Float = 0.42
    /// In the store, in the size of a pack on its peg: how far the wall is behind the packs and how far the pegs stick out before
    /// them, a price tag, and the "Coming soon!" hanger with how far its hole is from its top.
    public static let wall: Float = -5, tip: Float = 1.7
    public static let tagW: Float = 5.9, tagH: Float = 2.35
    public static let hangerW: Float = 5.7, hangerH: Float = 7.6, hangerHole: Float = 0.62
}

/// All that one frame shows. The renderer draws nothing that isn't in here, so a picture can come from the game or a test.
public struct Picture: Sendable {
    public struct Backdrop: Equatable, Sendable {
        public var tint: SIMD3<Float>, dark: Float, flash: Float, tilt: SIMD2<Float>

        public init(tint: SIMD3<Float> = [0.18, 0.42, 0.36], dark: Float = 0, flash: Float = 0, tilt: SIMD2<Float> = .zero) {
            self.tint = tint
            self.dark = dark
            self.flash = flash
            self.tilt = tilt
        }
    }

    public struct Pack: Sendable {
        public var model: float4x4, front: Art, back: Art
        /// Its top is torn off.
        public var isTorn: Bool
        /// Cards in the wrapper, which never poke through its front, however the foil bends. For that the pack has to face the camera.
        public var inside: [Card]
        /// How strongly light spills out of its mouth.
        public var glow: Float
        /// Packs of a higher order are drawn later. The cards in a torn one clear the depth, so it covers every pack of a lower order, however near.
        public var order: Int
        /// The back of a sealed pack that lies face up can't be seen, and leaving it out halves the cost.
        public var hasBack = true
        /// Its foil can't be seen any more, only the light that it has turned into, which is in leak.
        public var isLight = false
        public var shadow: Shadow?, leak: Leak?

        public init(model: float4x4 = Pose().matrix, front: Art, back: Art, isTorn: Bool = false, inside: [Card] = [], glow: Float = 0, order: Int = 0) {
            self.order = order
            self.model = model
            self.front = front
            self.back = back
            self.isTorn = isTorn
            self.inside = inside
            self.glow = glow
        }
    }

    /// What a pack casts on whatever lies below it.
    public struct Shadow: Equatable, Sendable {
        /// 0 while the pack lies there and 1 while it is held up, and how much there is of the shadow.
        public var lift: Float, dark: Float

        public init(lift: Float = 0, dark: Float = 1) {
            self.lift = lift
            self.dark = dark
        }
    }

    /// The light of a pack near the ball. All but the time go from 0 to 1.
    public struct Leak: Equatable, Sendable {
        /// How strongly it leaks from the two ends, and how far it has risen before the burst.
        public var strength: Float, rise: Float
        /// How far the pack has turned into light, and how far the ball has drawn that in.
        public var turned: Float, drawn: Float
        /// It stands still for players who want less motion.
        public var time: Float

        public init(strength: Float = 0, rise: Float = 0, turned: Float = 0, drawn: Float = 0, time: Float = 0) {
            self.strength = strength
            self.rise = rise
            self.turned = turned
            self.drawn = drawn
            self.time = time
        }
    }

    /// The wooden table seen from above, lit by a lamp over the ball and one over the packs.
    public struct Table: Equatable, Sendable {
        public var model: float4x4, size: SIMD2<Float>
        /// Where the ball is on it, with its radius, and what the packs take up. Both are measured from the table's middle.
        public var ball: SIMD3<Float>, packs: SIMD4<Float>
        /// How far the halves of the ball are apart and how far it has rolled, for its shadow, and how much light it gives.
        public var apart: Float, shift: Float, lit: Float

        public init(model: float4x4, size: SIMD2<Float>, ball: SIMD3<Float>, packs: SIMD4<Float>, apart: Float = 0, shift: Float = 0, lit: Float = 0) {
            self.model = model
            self.size = size
            self.ball = ball
            self.packs = packs
            self.apart = apart
            self.shift = shift
            self.lit = lit
        }
    }

    /// The Poké Ball: a badge of enamel and gold, whose halves slide apart over a lining of foil. In its own size its radius is 1.
    public struct Ball: Equatable, Sendable {
        public var model: float4x4
        /// How far the halves are apart, and how far it has wobbled to a side, from -1 to 1.
        public var open: Float, wobble: Float
        /// The light inside, that of the button, that out of the slit, and that out of the whole ball as it bursts.
        public var lit: Float, button: Float, fan: Float, burst: Float
        public var tilt: SIMD2<Float>, time: Float

        public init(model: float4x4, open: Float = 0, wobble: Float = 0, lit: Float = 0, button: Float = 0, fan: Float = 0, burst: Float = 0, tilt: SIMD2<Float> = .zero, time: Float = 0) {
            self.model = model
            self.open = open
            self.wobble = wobble
            self.lit = lit
            self.button = button
            self.fan = fan
            self.burst = burst
            self.tilt = tilt
            self.time = time
        }

        private var angle: Float { wobble * 0.2 }
        /// It rolls on its lower edge, and rocks. The point where it touches the table is the middle of the turn.
        public var body: Pose {
            let low: Float = 0.9
            return Pose(position: [low * sin(angle) + angle * 0.53, low * (cos(angle) - 1), 0], rotation: [0, angle * 0.8, -angle])
        }
    }

    /// Darkens the room around the ball, and covers it for the opening.
    public struct Veil: Equatable, Sendable {
        /// The middle of the ball and its radius, and how far the corners of the screen are.
        public var ball: SIMD3<Float>, far: Float
        /// How dark it is, and how much is covered, in this colour.
        public var dark: Float, cover: Float, colour: SIMD3<Float>
        /// It lies over the packs of a lower order.
        public var order: Int

        public init(ball: SIMD3<Float>, far: Float, dark: Float = 0, cover: Float = 0, colour: SIMD3<Float> = .zero, order: Int) {
            self.ball = ball
            self.far = far
            self.dark = dark
            self.cover = cover
            self.colour = colour
            self.order = order
        }
    }

    public struct Card: Sendable {
        public var model: float4x4, bend: Float, dim: Float
        public var face: Art, back: Art, foil: Foil?

        public init(model: float4x4 = Pose().matrix, bend: Float = 0, dim: Float = 1, face: Art, back: Art, foil: Foil? = nil) {
            self.model = model
            self.bend = bend
            self.dim = dim
            self.face = face
            self.back = back
            self.foil = foil
        }
    }

    /// The glow, rays and shock ring behind the last card. t is the seconds since the rays and the ring began, and
    /// negative without them: before the card is turned, and for players who want less motion.
    public struct Burst: Equatable, Sendable {
        public var place: SIMD3<Float>, t: Float, charge: Float, strength: Float, colour: SIMD3<Float>

        public init(place: SIMD3<Float>, t: Float = -1, charge: Float = 0, strength: Float = 1, colour: SIMD3<Float>) {
            self.place = place
            self.t = t
            self.charge = charge
            self.strength = strength
            self.colour = colour
        }
    }

    public struct Spark: Sendable {
        /// w is the size.
        public var place: SIMD4<Float>, colour: SIMD4<Float>

        public init(place: SIMD4<Float> = .zero, colour: SIMD4<Float> = .zero) {
            self.place = place
            self.colour = colour
        }
    }

    /// The store: a pegboard with what hangs on it. All else is drawn over it.
    public struct Store: Sendable {
        /// The board, lit from above each lane. Its picture scrolls, and it stays where it is.
        public struct Wall: Equatable, Sendable {
            public var model: float4x4, size: SIMD2<Float>
            /// How far it has scrolled, and the distance between two pegs.
            public var scroll: Float, pitch: Float
            /// The size of a pack on its peg, and the heights of the pegs and of the floor, from the wall's middle.
            public var s: Float, peg: Float, floor: Float

            public init(model: float4x4, size: SIMD2<Float>, scroll: Float, pitch: Float, s: Float, peg: Float, floor: Float) {
                self.model = model
                self.size = size
                self.scroll = scroll
                self.pitch = pitch
                self.s = s
                self.peg = peg
                self.floor = floor
            }
        }

        /// A chrome peg, with the holder of its price tag. The model is where a pack hangs on it, in that pack's size.
        public struct Peg: Sendable {
            public var model: float4x4
            /// What hangs on it casts this on the wall, where a hanger's is smaller than a pack's. dark is how much there is of it.
            public var shadow: SIMD2<Float>, dark: Float
            /// The tag, and how much of it is there.
            public var tag: float4x4, label: Art, shown: Float

            public init(model: float4x4, shadow: SIMD2<Float> = [1, 1], dark: Float = 1, tag: float4x4, label: Art, shown: Float = 1) {
                self.model = model
                self.shadow = shadow
                self.dark = dark
                self.tag = tag
                self.label = label
                self.shown = shown
            }
        }

        /// A cardboard sign, which turns around the hole that it hangs by.
        public struct Hanger: Sendable {
            public var model: float4x4, front: Art, back: Art

            public init(model: float4x4, front: Art, back: Art) {
                self.model = model
                self.front = front
                self.back = back
            }
        }

        /// A plain dark sheet, which stands for a pack in the shade. The model is its middle, and it lets through what is behind it
        /// by what is missing to 1.
        public struct Sheet: Sendable {
            public var model: float4x4, shade: Float

            public init(model: float4x4, shade: Float = 1) {
                self.model = model
                self.shade = shade
            }
        }

        public var wall: Wall, pegs: [Peg] = [], hangers: [Hanger] = [], packs: [Pack] = [], stock: [Sheet] = [], shades: [Sheet] = []
        /// Darkens the wall behind the pack that the player looks at, from this height on.
        public var dark: Float = 0, darkFrom: Float = 2.2

        public init(wall: Wall) { self.wall = wall }
    }

    public var eye = SIMD3<Float>(0, Viewport.middle, 30)
    public var time: Float = 0
    /// Where the light on the cards comes from.
    public var light = SIMD2<Float>()
    /// How the studio that the foil reflects is turned.
    public var environment = SIMD3<Float>()
    /// There is none while the table or the store covers it.
    public var backdrop: Backdrop? = Backdrop()
    public var store: Store?, collection: Collection?
    public var table: Table?, ball: Ball?, veil: Veil?
    public var packs: [Pack] = []
    /// They are drawn over the packs.
    public var cards: [Card] = []
    public var burst: Burst?
    public var sparks: [Spark] = []

    public init() {}
}
