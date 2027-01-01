import Drawing
import simd

/// A card that glides towards its target pose (web/src/gl/card.ts).
struct Card {
    let info: CardInfo, back: Art
    private(set) var face: Art, foil: Foil?

    var pose = Pose(), to = Pose()
    var flip = Spring(freq: 8.5, damp: 0.62)
    var bendTo: Float = 0, rate: Float = 14, dim: Float = 1
    var isVisible = false
    private var bend: Float = 0, turned = SIMD3<Float>()
    /// On top of where it glides, for this frame.
    var shiver = SIMD3<Float>(), swell: Float?

    init(_ info: CardInfo, back: Art) {
        self.info = info
        self.back = back
        face = Colours.plain(info)
        flip.set(.pi)
    }

    /// Shows its picture, unless that is among the ones that couldn't be had.
    mutating func load(pattern: Foil.Pattern, without missing: Set<Art>) {
        guard let image = info.image.map(Art.image), !missing.contains(image) else { return }
        face = image
        // Foil on a plain card would shine around a Pokémon that isn't there.
        if let mask = info.mask.map(Art.mask), !missing.contains(mask) { foil = Foil(pattern: pattern, mask: mask) }
    }

    /// Shows another picture of the same card.
    mutating func sharpen(_ image: Art) { face = image }

    /// Until the player turns it over.
    var isFaceDown: Bool { flip.to != 0 }
    /// Whether its back is out of view. Until then nothing may show what is on its face, and dim darkens the back too.
    var showsFace: Bool { !isFaceDown && abs(flip.x) < .pi / 2 }

    mutating func snap() {
        pose = to
        turned = to.rotation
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

    private var model: float4x4 {
        var p = pose
        p.rotation += shiver
        if let swell { p.scale = swell }
        return p.matrix
    }

    var picture: Picture.Card { .init(model: model, bend: bend, dim: dim, face: face, back: back, foil: foil) }

    /// How far a ray goes until it meets the card, if it does.
    func distance(from eye: SIMD3<Float>, along ray: SIMD3<Float>) -> Float? {
        let into = model.inverse, a = into * SIMD4(eye, 1), b = into * SIMD4(ray, 0)
        guard abs(b.z) > 1e-6 else { return nil }
        let t = -a.z / b.z, x = a.x + b.x * t, y = a.y + b.y * t
        return t > 0 && abs(x) <= Size.cardW / 2 && abs(y) <= Size.cardH / 2 ? t : nil
    }
}
