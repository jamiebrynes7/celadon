import Drawing
import Game
import simd

/// A frame described by a few numbers (ios/compare/stills.json), which web/compare draws with the web game's modules.
struct Still: Decodable {
    struct Pack: Decodable { var rotation: SIMD3<Float>, isTorn: Bool?, glow: Float? }
    struct Card: Decodable { var index: Int, rotation: SIMD3<Float>, bend: Float?, dim: Float? }
    /// Laid out as for two piles and half-open packs.
    struct Table: Decodable { var apart: Float?, shift: Float?, lit: Float? }
    struct Ball: Decodable { var open: Float?, wobble: Float?, lit: Float?, button: Float?, fan: Float?, burst: Float?, tilt: SIMD2<Float>? }
    /// A pack on the table or in the player's hand. leak is its strength, rise, how far it has turned, and how far it is drawn in.
    struct Lying: Decodable {
        var position: SIMD3<Float>, rotation: SIMD3<Float>, s: Float, order: Int, lift: Float, dark: Float?
        var seen: Int?, leak: SIMD4<Float>?, isLight: Bool?, squeeze: Float?
    }
    /// The wall with its pegs, from this far along it. swing is that of all that hangs there, and near how the pack is turned that the
    /// player looks at, which is the one of the first peg.
    struct Store: Decodable {
        struct Peg: Decodable {
            var set: String, label: String, shade: Float?
            /// Of a hanger: its colour, how far it is turned, and what its back says.
            var colour: Int?, turn: Float?, before: String?, seen: Int?, needed: Int?
        }
        var scroll: Float, swing: Float, near: SIMD3<Float>?, pegs: [Peg]
    }
    /// What the player does on the collection's tab, and how many seconds pass after each. drag is where a finger is put down, and how
    /// far it moves to the side. It stays there.
    struct Step: Decodable {
        var seconds: Double
        var spine: Int?, pocket: Int?, turn: Int?, drag: SIMD3<Float>?
    }
    var name: String
    var collection: [Step]?
    var store: Store?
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

        var wrapper: PackArt { PackArt(front: .image(front), back: .image(back)) }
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
        if let store { p.store = picture(of: store, files, view) }
        if let table { put(table, files, view, into: &p) }
        if let burst { p.burst = .init(place: middle - [0, 0, 3], t: burst.x, charge: burst.y, strength: burst.z, colour: [1, 0.8, 0.42]) }
        return p
    }

    /// As Catcher does it.
    private func put(_ table: Table, _ files: Files, _ view: Viewport, into p: inout Picture) {
        let layout = HomeLayout(view, piles: 2, hasHalfOpen: true), middle = Viewport.middle, b = ball ?? Ball(), at = SIMD3(layout.ball.x, layout.ball.y, layout.radius), packs = layout.packs
        p.backdrop = nil
        p.table = .init(
            model: Pose(position: [0, middle, Catcher.table]).matrix, size: [view.w * 2, view.h * 1.5], ball: [at.x, at.y - middle, at.z],
            packs: [packs.x, packs.y - middle, packs.w * 0.62, packs.h * 0.72], apart: table.apart ?? 0, shift: table.shift ?? 0, lit: table.lit ?? 0
        )
        p.ball = .init(model: Pose(position: [at.x, at.y, Catcher.table], scale: at.z).matrix, open: b.open ?? 0, wobble: b.wobble ?? 0, lit: b.lit ?? 0, button: b.button ?? 0, fan: b.fan ?? 0, burst: b.burst ?? 0, tilt: b.tilt ?? .zero, time: p.time)
        if let veil { p.veil = .init(ball: at, far: length(SIMD2(view.w, view.h)) / 2, dark: veil.x, cover: veil.y, colour: [1, 0.98, 0.91], order: -20) }
        p.packs += (lying ?? []).map { l in
            let shelf = ShelfPack(id: 0, art: files.wrapper)
            shelf.pose = Pose(position: l.position, rotation: l.rotation, scale: l.s)
            shelf.squeeze = l.squeeze ?? 0
            shelf.order = l.order
            shelf.shadow = .init(lift: l.lift, dark: l.dark ?? 1)
            shelf.showProgress(cards: files.cards.count, seen: l.seen ?? 0, cardBack: .image(files.cardBack))
            var pack = shelf.picture()
            pack.isLight = l.isLight ?? false
            if let k = l.leak { pack.leak = .init(strength: k.x, rise: k.y, turned: k.z, drawn: k.w, time: p.time) }
            return pack
        }
    }

    /// As StorePhase does it.
    private func picture(of store: Store, _ files: Files, _ view: Viewport) -> Picture.Store {
        let layout = StoreLayout(view, count: store.pegs.count), rack = Pose(position: [-store.scroll, 0, 0]).matrix
        var p = Picture.Store(wall: layout.wall(view, scroll: store.scroll))
        if store.near != nil { p.dark = StoreLayout.nearDark }
        for (i, peg) in store.pegs.enumerated() {
            let x = Float(i) * layout.pitch, model = rack * Pose(position: [x, layout.peg, 0], scale: layout.s).matrix, isNear = i == 0 && store.near != nil
            let own = Peg(peg.set, peg.label == "coming" ? .coming : peg.label == "gift" ? .gift : .price(60))
            own.step(0, swing: store.swing, isNear: false, isBare: false)
            p.pegs.append(own.picture(model))
            if let before = peg.before {
                let hanger = Hanger(peg.colour ?? 0, .init(before: before, progress: peg.seen.map { .init(seen: $0, needed: peg.needed ?? 0) }))
                p.hangers.append(hanger.picture(model * Pose(rotation: Hanger.rotation(turn: peg.turn ?? 0, swing: store.swing)).matrix))
                continue
            }
            let stock = Stock(lean: [0.05, -0.04, 0.06])
            stock.step(0, swing: store.swing)
            p.stock += stock.picture(on: model)
            let shelf = ShelfPack(id: 0, art: files.wrapper)
            shelf.pose = layout.hanging(at: x, swing: store.swing)
            if isNear, let turn = store.near { shelf.pose = layout.nearPose(at: store.scroll, rotation: turn) }
            let pack = shelf.picture(on: rack)
            p.packs.append(pack)
            if let shade = peg.shade { p.shades.append(Stock.shade(over: pack, shade)) }
        }
        return p
    }
}
