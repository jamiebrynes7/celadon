import Drawing
import Foundation
import simd

/// A card on its way out of its pocket, held up, or on its way back (web/src/collection/held-card.ts).
final class HeldCard {
    /// Seconds that a card takes to slide out of its pocket before it comes closer.
    private static let slide: Float = 0.17

    /// By its place among all pockets of the binder.
    let pocket: Int
    private let world: World, gallery: Gallery
    private var card: Card, time: Float = 0
    private var isBack = false, isGone = false
    /// It slides down into its pocket.
    private var isIn = false
    /// What it has pictures of.
    private(set) var art: Set<Art>

    /// The pictures to have before a card is taken out. The large one follows.
    static func art(_ owned: OwnedCard, cardBack: String?) -> Set<Art> {
        Set([owned.small.map(Art.image), owned.mask.map(Art.mask), cardBack.map(Art.image)].compactMap(\.self))
    }

    /// missing has those of them that couldn't be had.
    init(_ info: Pocket, _ owned: OwnedCard, at pocket: Int, foil: String, cardBack: String?, without missing: Set<Art>, from place: HomeLayout.Place, world: World, gallery: Gallery) {
        self.pocket = pocket
        self.world = world
        self.gallery = gallery
        let small = CardInfo(id: owned.id, number: info.number, name: info.name, rarity: info.rarity, type: owned.type, image: owned.small, mask: owned.mask, isNew: false, coins: 0)
        card = Card(small, back: .of(cardBack, without: missing, or: .plainBack))
        card.load(pattern: Foil.Pattern(named: foil), without: missing)
        card.flip.set(0)
        card.to = Pose(position: [place.x, place.y, 0.12], scale: place.s)
        card.snap()
        // Not the back, because it is that of every other card too.
        art = HeldCard.art(owned, cardBack: nil)
        if case .image = card.face, let large = owned.image.map(Art.image) { sharpen(large) }
    }

    private func sharpen(_ large: Art) {
        gallery.fetch([large]) { [self] missing in
            guard missing.isEmpty else { return }
            guard !isGone else { return gallery.forget([large]) }
            let small = card.face
            card.sharpen(large)
            art.insert(large)
            guard small != large else { return }
            art.remove(small)
            gallery.forget([small])
        }
    }

    func putBack() {
        isBack = true
        time = 0
    }

    /// Returns whether it's in its pocket again.
    func step(_ dt: Float, from place: HomeLayout.Place, near: HomeLayout.Place) -> Bool {
        let at = card.pose.position, now = world.time, above = SIMD3(place.x, place.y + Size.cardH * place.s * 0.42, BinderLayout.veilZ + 0.35)
        time += dt
        if !isBack, time > HeldCard.slide {
            card.to = Pose(position: [near.x, near.y + sin(now * 1.3) * 0.05, BinderLayout.nearZ], rotation: [world.lean.x, world.lean.y, sin(now * 0.7) * 0.012], scale: near.s)
            // It speeds up, and once it's there it follows the finger closely.
            card.rate += (13 - card.rate) * ease(3, dt)
        } else {
            card.to = Pose(position: above, scale: place.s)
            card.rate = isBack ? 10 : 13
            if isBack, hypot(at.x - above.x, at.y - above.y) < 0.35 * place.s * Size.cardH, at.z < BinderLayout.veilZ + 0.75 { isIn = true }
            if isIn {
                card.to.position = [place.x, place.y, 0.1]
                card.rate = 15
            }
        }
        card.step(dt)
        return isIn && hypot(card.pose.position.x - place.x, card.pose.position.y - place.y) < 0.02
    }

    func remove() {
        isGone = true
        gallery.forget(art)
    }

    var picture: Picture.Card { card.picture }
}
