import Metal
import simd

/// All that one frame shows. The renderer draws nothing that isn't in here, so a picture can come from the game, a scene or a test.
struct Picture {
    struct Backdrop {
        var tint = SIMD3<Float>(0.18, 0.42, 0.36), dark: Float = 0, flash: Float = 0
        var tilt = SIMD2<Float>()
    }

    struct Pack {
        var pose = Pose()
        /// How far across it is torn, from 0 to 1.06.
        var tear: Float = 0
        var open: Float = 1
        /// 1 tears to the right, and -1 to the left.
        var direction: Float = 1
        /// How much the line to tear along shimmers.
        var hint: Float = 0
        /// The torn-off strip's own movement within the pack. None once it is gone.
        var strip: Pose? = Pose()
        /// Cards are inside, and the pack faces the camera.
        var isLayered = false
        var mouth: Mouth?
    }

    /// The light in the pack's mouth, from one side to the other.
    struct Mouth {
        var from: Float, to: Float, strength: Float
    }

    struct Card {
        var pose = Pose()
        var bend: Float = 0, dim: Float = 1
        var art: MTLTexture?, mask: MTLTexture?
    }

    struct Burst {
        var t: Float = -1, charge: Float = 0, strength: Float = 1
        var colour = SIMD3<Float>()
    }

    struct Spark {
        /// w is the size.
        var place = SIMD4<Float>(), colour = SIMD4<Float>()
    }

    var eye = SIMD3<Float>(0, 0.2, 30)
    var time: Float = 0
    var light = SIMD2<Float>()
    /// How the studio is turned.
    var environment = SIMD3<Float>()
    var backdrop: Backdrop? = Backdrop()
    var pack: Pack?
    var cards: [Card] = []
    var burst: Burst?
    var sparks: [Spark] = []
    /// Flecks of foil, 48 at most.
    var flecks: [float4x4] = []
}

/// What the camera sees at the cards' distance, in world units, and points of the screen per unit.
struct Viewport {
    static let fov: Float = 28 * .pi / 180
    var width: Float = 402, height: Float = 812
    private var slope: Float { tan(Viewport.fov / 2) }

    var aspect: Float { width / height }
    var distance: Float { max(15.6 / 2 / slope, 8.9 / 2 / slope / aspect) }
    var h: Float { 2 * distance * slope }
    var w: Float { h * aspect }
    var points: Float { height / h }
    /// How large a point sprite of size 1 is at a distance of 1, for a picture of this many pixels.
    func pointScale(pixels: Float) -> Float { pixels / (2 * slope) }

    /// The point at the cards' distance under a point of the screen.
    func at(_ x: Float, _ y: Float) -> SIMD2<Float> {
        SIMD2((x / width * 2 - 1) * w / 2, (1 - y / height * 2) * h / 2 + 0.2)
    }
}
