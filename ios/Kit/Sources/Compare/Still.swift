import Drawing
import simd

/// A frame described by numbers alone (ios/compare/stills.json), which web/compare draws with the web game's modules.
struct Still: Decodable {
    struct Pack: Decodable { var rotation: SIMD3<Float>, isTorn: Bool?, glow: Float? }
    struct Card: Decodable { var index: Int, rotation: SIMD3<Float>, bend: Float?, dim: Float? }
    /// ball is its middle and radius, and packs the middle and size of what they take up.
    struct Table: Decodable { var ball: SIMD3<Float>, packs: SIMD4<Float>, apart: Float?, shift: Float?, lit: Float? }
    struct Ball: Decodable { var open: Float?, wobble: Float?, lit: Float?, button: Float?, fan: Float?, burst: Float?, tilt: SIMD2<Float>? }
    /// A pack on the table or in the player's hand. leak is its strength, rise, how far it has turned, and how far it is drawn in.
    struct Lying: Decodable {
        var position: SIMD3<Float>, rotation: SIMD3<Float>, s: Float, order: Int, lift: Float, dark: Float?
        var seen: Int?, leak: SIMD4<Float>?, isLight: Bool?, squeeze: Float?
    }
    var name: String
    var table: Table?, ball: Ball?, lying: [Lying]?
    /// How dark it is, and how much is covered.
    var veil: SIMD2<Float>?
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
            var wrapper = Picture.Pack(model: Pose(position: middle, rotation: pack.rotation).matrix, front: .image(files.front), back: .image(files.back), isTorn: pack.isTorn ?? false, glow: pack.glow ?? 0)
            if let inside {
                wrapper.inside = files.cards.indices.map { i in
                    let at = SIMD3(0, -0.45 + inside, (5 - Float(i)) * Size.cardT * 0.5).turned(by: pack.rotation)
                    return files.card(i, Pose(position: at + middle, rotation: pack.rotation + [0, .pi, 0], scale: 0.97))
                }
            }
            p.packs = [wrapper]
        }
        if let card { p.cards = [files.card(card.index, Pose(position: middle, rotation: card.rotation), bend: card.bend ?? 0, dim: card.dim ?? 1)] }
        if let table { put(table, files, view, into: &p) }
        if let burst { p.burst = .init(place: middle - [0, 0, 3], t: burst.x, charge: burst.y, strength: burst.z, colour: [1, 0.8, 0.42]) }
        return p
    }

    /// As Catcher and ShelfPack do it.
    private func put(_ table: Table, _ files: Files, _ view: Viewport, into p: inout Picture) {
        let middle = Viewport.middle, high: Float = -0.6, at = table.ball, b = ball ?? Ball()
        p.backdrop = nil
        p.table = .init(
            model: Pose(position: [0, middle, high]).matrix, size: [view.w * 2, view.h * 1.5], ball: [at.x, at.y - middle, at.z],
            packs: [table.packs.x, table.packs.y - middle, table.packs.z * 0.62, table.packs.w * 0.72], apart: table.apart ?? 0, shift: table.shift ?? 0, lit: table.lit ?? 0
        )
        p.ball = .init(model: Pose(position: [at.x, at.y, high], scale: at.z).matrix, open: b.open ?? 0, wobble: b.wobble ?? 0, lit: b.lit ?? 0, button: b.button ?? 0, fan: b.fan ?? 0, burst: b.burst ?? 0, tilt: b.tilt ?? .zero, time: p.time)
        if let veil { p.veil = .init(ball: at, far: length(SIMD2(view.w, view.h)) / 2, dark: veil.x, cover: veil.y, colour: [1, 0.98, 0.91], order: -20) }
        p.packs += (lying ?? []).map { l in
            var model = Pose(position: l.position, rotation: l.rotation, scale: l.s).matrix
            model[0] *= 1 - 0.65 * (l.squeeze ?? 0)
            model[1] *= 1 + 0.3 * (l.squeeze ?? 0)
            let seen = l.seen ?? 0
            let inside = (0 ..< (seen > 0 ? min(3, 11 - seen) : 0)).map(Float.init).map { i in
                Picture.Card(model: model * Pose(position: [(i - 1) * 0.14, 1.85 - i * 0.12, (1 - i) * 0.06], rotation: [0, .pi, (1 - i) * 0.035], scale: 0.97).matrix, face: .image(files.cardBack), back: .image(files.cardBack))
            }
            var pack = Picture.Pack(model: model, front: .image(files.front), back: .image(files.back), isTorn: seen > 0, inside: inside, order: l.order)
            pack.isLight = l.isLight ?? false
            pack.shadow = .init(lift: l.lift, dark: l.dark ?? 1)
            if let k = l.leak { pack.leak = .init(strength: k.x, rise: k.y, turned: k.z, drawn: k.w, time: p.time) }
            return pack
        }
    }
}
