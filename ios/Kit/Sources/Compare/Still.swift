import Drawing
import simd

/// A frame described by numbers alone (ios/compare/stills.json), which web/compare draws with the web game's modules.
struct Still: Decodable {
    struct Pack: Decodable { var rotation: SIMD3<Float>, isTorn: Bool?, glow: Float? }
    struct Card: Decodable { var index: Int, rotation: SIMD3<Float>, bend: Float?, dim: Float? }
    var name: String
    var pack: Pack?, card: Card?
    /// All cards are in the pack, and stick out this far.
    var inside: Float?
    var light: SIMD2<Float>?, environment: SIMD3<Float>?, burst: SIMD3<Float>?, tint: SIMD3<Float>?
    var time: Float?, dark: Float?, flash: Float?

    /// The files of an opened pack, as pack.json in its folder names them.
    struct Files: Decodable {
        struct Card: Decodable { var image: String, mask: String? }
        var front: String, back: String, cardBack: String, cards: [Card]

        var all: [Art] { [front, back, cardBack].map(Art.image) + cards.flatMap { [Art.image($0.image)] + ($0.mask.map { [Art.mask($0)] } ?? []) } }

        func card(_ i: Int, _ pose: Pose, bend: Float = 0, dim: Float = 1) -> Picture.Card {
            .init(model: pose.matrix, bend: bend, dim: dim, face: .image(cards[i].image), back: .image(cardBack), foil: cards[i].mask.map { Foil(pattern: .starlight, mask: .mask($0)) })
        }
    }

    func picture(of files: Files, view: Viewport) -> Picture {
        let middle = SIMD3<Float>(0, 0.35, 0)
        var p = Picture()
        p.eye.z = view.distance
        p.time = time ?? 3
        p.light = light ?? .zero
        p.environment = environment ?? .zero
        p.backdrop = .init(tint: tint ?? [0.18, 0.42, 0.36], dark: dark ?? 0, flash: flash ?? 0)
        if let pack {
            p.pack = .init(model: Pose(position: middle, rotation: pack.rotation).matrix, front: .image(files.front), back: .image(files.back), isTorn: pack.isTorn ?? false, glow: pack.glow ?? 0)
            if let inside {
                p.pack?.inside = files.cards.indices.map { i in
                    let at = SIMD3(0, -0.45 + inside, (5 - Float(i)) * Size.cardT * 0.5).turned(by: pack.rotation)
                    return files.card(i, Pose(position: at + middle, rotation: pack.rotation + [0, .pi, 0], scale: 0.97))
                }
            }
        }
        if let card { p.cards = [files.card(card.index, Pose(position: middle, rotation: card.rotation), bend: card.bend ?? 0, dim: card.dim ?? 1)] }
        if let burst { p.burst = .init(place: middle - [0, 0, 3], t: burst.x, charge: burst.y, strength: burst.z, colour: [1, 0.8, 0.42]) }
        return p
    }
}
