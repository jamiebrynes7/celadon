import Drawing
import Foundation
import simd

/// From the pack's arrival until its cards are in the player's hand (web/src/opening/pack-phase.ts). A sealed wrapper falls
/// away from its cards, and out of a torn one come those that are left.
final class PackPhase {
    enum State { case arriving, emerging, falling, away }

    /// How far the cards of a torn pack stick out of it.
    private static let peek: Float = 2.3

    private(set) var state = State.arriving
    private let world: World, hand: Hand, front: Art, back: Art, isTorn: Bool
    /// Seconds in this state.
    private var t: Float = 0
    private var glow: Float = 0
    /// Where the pack is before it falls, and how far it has fallen. It comes in from above.
    private var place = SIMD3<Float>(0, 16, 0), fallen: Float = 0
    private var yaw = Spring(freq: 8, damp: 0.75), pitch = Spring(freq: 8, damp: 0.75), jolt = Spring(freq: 26, damp: 0.35)
    /// Backs of the cards that are left in a torn pack, until the real ones come out.
    private var peeking: [Pose]

    init(world: World, hand: Hand, front: Art, back: Art) {
        self.world = world
        self.hand = hand
        self.front = front
        self.back = back
        isTorn = hand.gone > 0
        // A torn one has to face the camera, as its cards show.
        if !isTorn { yaw.x = 1.6 }
        peeking = isTorn ? (0 ..< min(3, hand.cards.count - hand.gone)).map { i in
            let i = Float(i)
            return Pose(position: [(i - 1) * 0.14, -0.45 + PackPhase.peek - i * 0.12, (1 - i) * 0.06], rotation: [0, .pi, (1 - i) * 0.035], scale: 0.97)
        } : []
    }

    /// The cards are waiting for their pictures.
    var isHeldUp: Bool { state == .emerging && !hand.isLoaded && t >= 0.55 }

    private func go(_ next: State) {
        state = next
        t = 0
    }

    /// Lets go of the pack, wherever it is.
    func drop() { if state != .away { go(.falling) } }

    private var pose: Pose {
        Pose(position: place - [0, fallen, 0], rotation: [
            pitch.x - world.tilt.x * 0.8 + sin(world.time * 1.1) * 0.015,
            yaw.x + world.tilt.y * 0.9 + sin(world.time * 0.8) * 0.04,
            jolt.x * 0.12,
        ])
    }

    /// Also runs after the phase has ended, while the pack falls out of view.
    func step(_ dt: Float) {
        guard state != .away else { return }
        t += dt
        yaw.step(dt)
        pitch.step(dt)
        jolt.step(dt)
        let shines = state == .emerging && isTorn ? 0.95 * (1 - smooth(0.55, 1, t)) : 0
        glow += (shines - glow) * ease(12, dt)
        switch state {
        case .arriving:
            place += (SIMD3(0, Hand.height, 0) - place) * ease(isTorn ? 9 : 6, dt)
            // Long enough to see which wrapper it is.
            if t > (isTorn ? 0.55 : 1.2) { takeOut() }
        case .emerging: stepEmerging(dt)
        case .falling:
            fallen += (6 + t * 60) * dt
            if fallen > 20 { go(.away) }
        case .away: break
        }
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
        place += (SIMD3(0, Hand.height, 0) - place) * ease(6, dt)
        if !hand.isLoaded { t = min(t, 0.55) }
        let drop = max(0, t - 0.62)
        fallen = drop * drop * 46
        if hand.isLoaded {
            peeking = []
            placeCards(rise: isTorn ? lerp(PackPhase.peek, 3.4, smooth(0.3, 0.75, t)) : 0, settle: smooth(0.75, 1.2, t))
            hand.step(dt)
        }
        if t > 1.2 { go(.away) }
    }

    /// Poses the cards inside the wrapper, risen this far out of it. At settle 1 they float free.
    private func placeCards(rise: Float, settle: Float) {
        let free = 1 - settle, r = pose.rotation
        for i in hand.gone ..< hand.cards.count {
            let depth = lerp((Float(hand.last) / 2 - Float(i)) * Size.cardT * 0.5, -Float(i) * Size.cardT * 1.25, settle)
            let p = SIMD3(0, -0.45 + rise, depth).turned(by: r)
            let snaps = t < 0.2 || !hand.cards[i].isVisible
            hand.cards[i].isVisible = true
            hand.cards[i].flip.set(.pi)
            hand.cards[i].to = Pose(position: [p.x * free + place.x, lerp(p.y, 0, settle) + place.y, p.z + place.z], rotation: r * free, scale: lerp(0.97, 1, settle))
            hand.cards[i].rate = 60
            if snaps { hand.cards[i].snap() }
        }
    }

    /// The wrapper. What is left in the hand is in it for as long as it could poke through.
    var picture: Picture.Pack? {
        guard state != .away else { return nil }
        let model = pose.matrix
        var inside = peeking.map { Picture.Card(model: model * $0.matrix, face: .plainBack, back: hand.cards[0].back) }
        if holdsCards { inside += hand.cards.filter(\.isVisible).map(\.picture) }
        return .init(model: model, front: front, back: back, isTorn: isTorn, inside: inside, glow: glow)
    }

    /// Whether the picture of the pack has the cards of the hand.
    var holdsCards: Bool { state == .emerging && t < 1.05 }
}
