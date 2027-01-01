import Drawing
import Foundation
import simd

/// What the player's hand may feel. The strength is from 0 to 1.
public enum Feel: Equatable, Sendable {
    /// The cards come out of the wrapper.
    case out
    case turn, putAway, charge, reveal, hit
    /// What the ball does with a pack.
    case shut, wobble, burst
    /// Light passes over the foil of a holo.
    case glint(Float)
    /// Something in the store or the collection is touched, and a pack becomes the player's.
    case touch, got
    /// A page of a binder is turned.
    case leaf
}

/// Everything on screen besides the pack and its cards, and how the player is looking at it (web/src/opening/world.ts).
final class World {
    var view: Viewport
    /// The player asked their phone for less motion, which they may do at any time.
    var isCalm: Bool
    let feel: (Feel) -> Void

    var tilt = Tilt()
    var luck: Luck
    private var sparks: Sparks
    /// Where the sparks go that are pulled.
    var pull = SIMD3<Float>()
    var burst: Picture.Burst?
    private(set) var time: Float = 0

    var tint = Colours.neutral, dark: Float = 0, flash: Float = 0
    private var tintNow = Colours.neutral, darkNow: Float = 0

    /// Kicks of the camera, forwards and sideways.
    var punch = Spring(freq: 11, damp: 0.55), shake = Spring(freq: 38, damp: 0.18)
    /// How far a drag has turned things.
    var tiltX = Spring(freq: 13, damp: 0.75), tiltY = Spring(freq: 13, damp: 0.75)
    /// That and the phone's motion together, as of this frame.
    private(set) var lean = SIMD2<Float>()
    /// How fast that changes, in radians per second.
    private var stir: Float = 0
    private var sweep: Float = 0
    private var light = SIMD2<Float>(), environment = SIMD3<Float>()

    init(view: Viewport, seed: UInt64, isCalm: Bool, feel: @escaping (Feel) -> Void) {
        self.view = view
        self.isCalm = isCalm
        self.feel = feel
        luck = Luck(state: seed)
        sparks = Sparks(luck: &luck)
    }

    func emit(_ n: Int, _ colour: SIMD3<Float>, _ style: Sparks.Style, _ make: (inout Luck) -> (at: SIMD3<Float>, v: SIMD3<Float>)) {
        sparks.emit(n, colour, style, luck: &luck, make)
    }

    /// Sends light across the cards.
    func sweepLight(_ strength: Float) { sweep = max(sweep, strength) }

    /// Puts out what the last card left glowing.
    func calm() {
        burst = nil
        dark = 0
    }

    /// Runs before the phase. turnsStudio is how much a tilt turns the reflections too.
    func begin(_ dt: Float, turnsStudio: Float) {
        time += dt
        tilt.step(dt)
        let before = lean
        lean = [tiltX.step(dt) + tilt.x, tiltY.step(dt) + tilt.y]
        stir = distance(lean, before) / max(dt, 0.001)
        sweep *= exp(-2.6 * dt)
        light = [tilt.y * 0.7 - sweep * 0.55, -tilt.x * 0.7 + sweep * 0.4]
        environment = [tilt.x * 0.8, tilt.y * 1.1 + lean.y * turnsStudio, 0]
    }

    /// Runs after the phase.
    func finish(_ dt: Float) {
        sparks.step(dt, time: time, tint: tint, pull: pull)
        tintNow = mix(tintNow, tint, ease(2.6, dt))
        flash *= exp(-4.2 * dt)
        darkNow += (dark - darkNow) * ease(6, dt)
        punch.step(dt)
        shake.step(dt)
    }

    private var eye: SIMD3<Float> { [shake.x * 0.18, Viewport.middle + shake.x * 0.11, view.distance * (1 - punch.x)] }

    /// A frame without the pack and the cards.
    var picture: Picture {
        var p = Picture()
        p.eye = eye
        p.time = time
        p.light = light
        p.environment = environment
        p.backdrop = .init(tint: tintNow, dark: darkNow, flash: flash, tilt: [lean.y, lean.x])
        p.burst = burst
        p.sparks = sparks.shown
        return p
    }

    /// Whether nothing moves but the dust. A hand is never quite still, which doesn't count.
    var isResting: Bool {
        stir < 0.1 && sparks.isResting && burst == nil && flash < 0.004 && distance(tint, tintNow) < 0.004 && abs(dark - darkNow) < 0.004
            && [punch, shake, tiltX, tiltY].allSatisfy(\.isResting)
    }

    /// The index of the card under a point of the screen.
    func card(at x: Float, _ y: Float, of cards: [Card]) -> Int? {
        let eye = eye, ray = SIMD3(view.at(x, y), 0) - SIMD3(0, Viewport.middle, view.distance)
        return cards.indices
            .compactMap { i in cards[i].isVisible ? cards[i].distance(from: eye, along: ray).map { (i, $0) } : nil }
            .min { $0.1 < $1.1 }?.0
    }

    /// Lets go of a tilt.
    func release() {
        tiltX.to = 0
        tiltY.to = 0
        // After a full turn, unwind the short way.
        tiltY.x -= (tiltY.x / (.pi * 2)).rounded() * .pi * 2
    }
}
