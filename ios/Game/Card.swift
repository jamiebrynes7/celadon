import simd

/// A card that glides towards its target pose (Card in web/src/gl/card.ts).
struct Card {
    let art: Art.Card
    var pose = Pose(), to = Pose()
    var flip = Spring(freq: 8.5, damp: 0.62)
    var bendTo: Float = 0, rate: Float = 14, isVisible = false
    var dim: Float = 1
    private var bend: Float = 0, turned = SIMD3<Float>()
    /// On top of where it glides, for this frame.
    var shiver = SIMD3<Float>(), swell: Float?

    init(_ art: Art.Card) { self.art = art }

    /// Whether its back is out of view. Until then nothing may show what is on its face.
    var showsFace: Bool { flip.to == 0 && abs(flip.x) < .pi / 2 }

    mutating func snap() {
        pose = to
        pose.rotation.y += flip.x
    }

    mutating func step(_ dt: Float) {
        let k = ease(rate, dt)
        flip.step(dt)
        pose.position += (to.position - pose.position) * k
        turned += (to.rotation - turned) * k
        pose.rotation = turned + [0, flip.x, 0]
        pose.scale += (to.scale - pose.scale) * k
        bend += (bendTo - bend) * ease(12, dt)
        shiver = .zero
        swell = nil
    }

    var picture: Picture.Card {
        var p = pose
        p.rotation += shiver
        if let swell { p.scale = swell }
        return .init(pose: p, bend: bend, dim: dim, art: art.art, mask: art.mask)
    }
}
