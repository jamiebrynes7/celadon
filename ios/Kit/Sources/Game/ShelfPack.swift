import Drawing
import simd

/// A sealed or torn pack, gliding towards its place (web/src/home/shelf-pack.ts).
package final class ShelfPack {
    /// How far the cards of a torn pack stick out of it.
    static let peek: Float = 2.3

    let id: Int
    package var art: PackArt
    /// As it glides, without what shakes it.
    package var pose = Pose()
    var to = Pose(), rate: Float = 9
    /// How far it is shaken away from where it glides, for this frame: x and y, and a turn.
    var rattle = SIMD3<Float>()
    /// 1 is long and thin.
    package var squeeze: Float = 0
    package var order = 0, hasBack = true, isVisible = true, isLight = false
    package var shadow: Picture.Shadow?, leak: Picture.Leak?
    private(set) var isTorn = false
    /// The backs of up to three of the cards that are left in a torn pack, until the real ones come out.
    private var peeking: [Pose] = [], cardBack = Art.plainBack

    package init(id: Int, art: PackArt) {
        self.id = id
        self.art = art
    }

    /// Once a card was seen the pack is torn, with the backs of some of the others showing.
    package func showProgress(cards: Int, seen: Int, cardBack: Art) {
        self.cardBack = cardBack
        isTorn = seen > 0
        peeking = isTorn ? (0 ..< max(0, min(3, cards - seen))).map { i in
            let i = Float(i)
            return Pose(position: [(i - 1) * 0.14, -0.45 + ShelfPack.peek - i * 0.12, (1 - i) * 0.06], rotation: [0, .pi, (1 - i) * 0.035], scale: 0.97)
        } : []
    }

    /// Takes the peeking cards away, when the real ones come out.
    func hideCards() { peeking = [] }

    func snap() { pose = to }

    /// Moves it along with what it lies on.
    func shift(x: Float) { pose.position.x += x }

    func step(_ dt: Float) {
        let k = ease(rate, dt)
        pose.position += (to.position - pose.position) * k
        pose.rotation += (to.rotation - pose.rotation) * k
        pose.scale += (to.scale - pose.scale) * k
    }

    /// Whether nobody could see it move any more.
    var isResting: Bool { distance(pose.position, to.position) < 0.004 && distance(pose.rotation, to.rotation) < 0.002 && abs(pose.scale - to.scale) < 0.0005 }

    /// table is where the table is that it lies on. cards are the real ones that are still in it.
    package func picture(on table: float4x4 = matrix_identity_float4x4, cards: [Picture.Card] = [], glow: Float = 0) -> Picture.Pack {
        var shaken = pose
        shaken.position += [rattle.x, rattle.y, 0]
        shaken.rotation.z += rattle.z
        var model = table * shaken.matrix
        model[0] *= 1 - 0.65 * squeeze
        model[1] *= 1 + 0.3 * squeeze
        // Only their backs show, so any face will do.
        let inside = peeking.map { Picture.Card(model: model * $0.matrix, face: .plainBack, back: cardBack) } + cards
        var p = Picture.Pack(model: model, front: art.front, back: art.back, isTorn: isTorn, inside: inside, glow: glow, order: order)
        p.hasBack = hasBack
        p.isLight = isLight
        p.shadow = shadow
        p.leak = leak
        return p
    }
}
