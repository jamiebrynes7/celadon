import Drawing
import Foundation
import simd

/// From the ball until the cards are in the player's hand (web/src/opening/pack-phase.ts). The ball leaves only the cards of a
/// pack that was sealed, and out of a torn one come those that are left.
final class PackPhase {
    enum State {
        /// Only the cards, growing out of the ball's light.
        case bare
        /// A torn pack, on its way to where its cards come out.
        case arriving
        case emerging, falling, away
    }

    private(set) var state: State
    private let world: World, hand: Hand
    /// As it came from the ball.
    private let shelf: ShelfPack
    /// Seconds in this state.
    private var t: Float = 0
    private var glow: Float = 0
    /// Where the pack is, and how large, before it falls, and how far it has fallen.
    private var place: SIMD3<Float>, scale: Float, fallen: Float = 0
    private var yaw = Spring(freq: 8, damp: 0.75), pitch = Spring(freq: 8, damp: 0.75), jolt = Spring(freq: 26, damp: 0.35)

    init(world: World, hand: Hand, shelf: ShelfPack) {
        self.world = world
        self.hand = hand
        self.shelf = shelf
        place = shelf.pose.position
        scale = shelf.pose.scale
        state = shelf.isTorn ? .arriving : .bare
        shelf.order = 0
        // From however it was held.
        pitch.x = shelf.pose.rotation.x
        yaw.x = shelf.pose.rotation.y
    }

    /// The cards are waiting for their pictures.
    var isHeldUp: Bool { !hand.isLoaded && (state == .emerging && t >= 0.55 || state == .bare && t >= 0.6) }
    /// Whether the cards are still in the pack.
    var isClosed: Bool { state == .arriving }

    private func go(_ next: State) {
        state = next
        t = 0
    }

    /// Lets go of the pack, wherever it is.
    func drop() { if state != .away { go(shelf.isTorn ? .falling : .away) } }

    private var pose: Pose {
        Pose(position: place - [0, fallen, 0], rotation: [
            pitch.x - world.tilt.x * 0.8 + sin(world.time * 1.1) * 0.015,
            yaw.x + world.tilt.y * 0.9 + sin(world.time * 0.8) * 0.04,
            jolt.x * 0.12,
        ], scale: scale)
    }

    /// Also runs after the phase has ended, while the pack falls out of view.
    func step(_ dt: Float) {
        guard state != .away else { return }
        t += dt
        if state != .falling {
            let k = ease(state == .arriving ? 9 : 6, dt)
            place += (SIMD3(0, Hand.height, 0) - place) * k
            scale += (1 - scale) * k
        }
        yaw.step(dt)
        pitch.step(dt)
        jolt.step(dt)
        let shines = state == .emerging ? 0.95 * (1 - smooth(0.55, 1, t)) : 0
        glow += (shines - glow) * ease(12, dt)
        switch state {
        case .bare: stepBare(dt)
        // Long enough to see which wrapper it is.
        case .arriving: if t > 0.55 { takeOut() }
        case .emerging: stepEmerging(dt)
        case .falling:
            fallen += (6 + t * 60) * dt
            if fallen > 20 { go(.away) }
        case .away: break
        }
        shelf.to = pose
        shelf.snap()
    }

    /// Only the backs of the cards show, and those are all alike, so they needn't have loaded yet.
    private func stepBare(_ dt: Float) {
        placeCards(rise: 0, settle: 1, turned: .zero)
        hand.step(dt)
        if t >= 0.6, hand.isLoaded { go(.away) }
    }

    private func takeOut() {
        go(.emerging)
        world.feel(.out)
        guard !world.isCalm else { return }
        jolt.v += 2.5
        world.punch.v += 0.5
        world.flash = 0.2
    }

    private func stepEmerging(_ dt: Float) {
        if !hand.isLoaded { t = min(t, 0.55) }
        let drop = max(0, t - 0.62)
        fallen = drop * drop * 46
        if hand.isLoaded {
            shelf.hideCards()
            placeCards(rise: lerp(ShelfPack.peek, 3.4, smooth(0.3, 0.75, t)), settle: smooth(0.75, 1.2, t), turned: pose.rotation)
            hand.step(dt)
        }
        if t > 1.2 { go(.away) }
    }

    /// Poses the cards inside the wrapper, risen this far out of it. At settle 1 they float free.
    private func placeCards(rise: Float, settle: Float, turned r: SIMD3<Float>) {
        let free = 1 - settle
        for i in hand.gone ..< hand.cards.count {
            let depth = lerp((Float(hand.last) / 2 - Float(i)) * Size.cardT * 0.5, -Float(i) * Size.cardT * 1.25, settle)
            let p = SIMD3(0, -0.45 + rise, depth).turned(by: r) * scale
            let snaps = state == .bare || t < 0.2 || !hand.cards[i].isVisible
            hand.cards[i].isVisible = true
            hand.cards[i].flip.set(.pi)
            hand.cards[i].to = Pose(position: [p.x * free + place.x, lerp(p.y, 0, settle) + place.y, p.z + place.z], rotation: r * free, scale: lerp(0.97, 1, settle) * scale)
            hand.cards[i].rate = 60
            if snaps { hand.cards[i].snap() }
        }
    }

    /// The wrapper, if there is one. What is left in the hand is in it for as long as it could poke through.
    var picture: Picture.Pack? {
        guard state != .away, shelf.isTorn else { return nil }
        return shelf.picture(cards: holdsCards ? hand.cards.filter(\.isVisible).map(\.picture) : [], glow: glow)
    }

    /// Whether the picture of the pack has the cards of the hand.
    var holdsCards: Bool { state == .emerging && t < 1.05 }
}
