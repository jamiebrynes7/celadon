import simd

/// The size of a sealed wrapper and of a card, in world units.
public enum Size {
    public static let packW: Float = 7, packH: Float = 11.6
    public static let cardW: Float = 6.3, cardH: Float = 8.8, cardT: Float = 0.05
    public static let cardRadius: Float = 0.3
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

        public init(model: float4x4 = Pose().matrix, front: Art, back: Art, isTorn: Bool = false, inside: [Card] = [], glow: Float = 0) {
            self.model = model
            self.front = front
            self.back = back
            self.isTorn = isTorn
            self.inside = inside
            self.glow = glow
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

    public var eye = SIMD3<Float>(0, Viewport.middle, 30)
    public var time: Float = 0
    /// Where the light on the cards comes from.
    public var light = SIMD2<Float>()
    /// How the studio that the foil reflects is turned.
    public var environment = SIMD3<Float>()
    public var backdrop = Backdrop()
    public var pack: Pack?
    /// They are drawn over the pack.
    public var cards: [Card] = []
    public var burst: Burst?
    public var sparks: [Spark] = []

    public init() {}
}
