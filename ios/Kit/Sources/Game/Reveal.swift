import Drawing
import Foundation
import simd

/// The last card: it shivers for a moment, then spins round. Only a holo gets the full show (web/src/opening/reveal.ts).
final class Reveal {
    private enum State { case waiting, charging, shown }

    private let world: World, colour: SIMD3<Float>, isHolo: Bool
    private var state = State.waiting, charge: Float = 0, settledAt = Float.infinity

    init(world: World, info: CardInfo) {
        self.world = world
        colour = Colours.light(info.type)
        isHolo = info.isHolo
        world.burst = .init(place: [0, Hand.height, -3], colour: Colours.gold)
        world.dark = 0.45
    }

    var isShown: Bool { state == .shown }
    /// False while the card still spins, so that an impatient tap doesn't skip past it.
    var isSettled: Bool { world.time > settledAt }

    func begin() {
        guard state == .waiting else { return }
        state = .charging
        world.dark = 1
        world.feel(.charge)
    }

    /// Runs after the card has moved, because the shiver is on top of that. Returns true when the card is turned over.
    func step(_ dt: Float, card: inout Card) -> Bool {
        guard var burst = world.burst else { return false }
        let time = world.time
        var isTurned = false
        switch state {
        case .waiting: burst.charge = 0.12 + 0.1 * sin(time * 2.6)
        case .charging:
            charge += dt / 0.62
            let c = smooth(0, 1, charge)
            burst.charge = c
            if !world.isCalm { card.shiver.z += sin(time * 74) * 0.022 * charge }
            card.swell = 1 - 0.07 * c
            // As often as the web does at 60 frames a second, however often this screen draws.
            if !world.isCalm, world.luck.unit() < 0.8 * dt * 60 {
                world.emit(2, Colours.gold, .init(size: 0.5, span: 0.5, drag: 0, fall: 0)) { l in
                    let a = l.unit() * 6.283
                    return ([cos(a) * 7.5, Hand.height + sin(a) * 8, 0], .zero)
                }
            }
            if charge >= 1 {
                // From 0 on, rays and a ring of light move over the whole screen.
                if !world.isCalm { burst.t = 0 }
                burst.strength = isHolo ? 1 : 0.22
                turnOver(&card)
                isTurned = true
            }
        case .shown:
            if !world.isCalm { burst.t += dt }
            burst.charge *= exp(-3 * dt)
            burst.colour = mix(burst.colour, colour, ease(3, dt))
        }
        world.burst = burst
        return isTurned
    }

    private func turnOver(_ card: inout Card) {
        state = .shown
        let isShow = isHolo && !world.isCalm
        settledAt = world.time + (isShow ? 1.2 : 0.7)
        // An odd number of half turns looks the same at rest, so extra spin can be added freely.
        card.flip.x = .pi * (isShow ? 3 : 1)
        card.flip.freq = isShow ? 6.4 : 8.5
        card.flip.damp = isShow ? 0.74 : 0.62
        card.flip.to = 0
        world.sweepLight(isHolo ? 2 : 0.8)
        world.dark = isHolo ? 0.35 : 0
        world.tint = colour
        world.feel(isHolo ? .hit : .reveal)
        guard !world.isCalm else { return }
        world.flash = isHolo ? 1 : 0.25
        world.punch.v += isHolo ? 2.4 : 0.7
        if isHolo { world.shake.v += 12 }
        world.emit(isHolo ? 150 : 24, isHolo ? mix(Colours.gold, colour, 0.45) : colour, .init(size: 0.95, span: 1.7, drag: 2.6, fall: 3.5)) { l in
            let a = l.unit() * 6.283, b = l.unit() * 6.283, k = 5 + l.unit() * 20
            return ([cos(a) * 3, Hand.height + sin(a) * 4.2, -0.5], [cos(b) * k, sin(b) * k, l.unit() * 8])
        }
    }
}
