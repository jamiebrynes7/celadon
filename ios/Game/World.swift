import simd

enum Colours {
    static let neutral = display(0x2F6A5C), gold = SIMD3<Float>(1, 0.8, 0.42)
    private static let types: [String: UInt32] = [
        "Fire": 0xC4532A, "Water": 0x2F7FC4, "Grass": 0x4C9A3C, "Lightning": 0xB8922A, "Psychic": 0x8A4FB8,
        "Fighting": 0xA8643C, "Colorless": 0x8A8F94, "Trainer": 0x6F7F8C, "Energy": 0x6F7F8C,
    ]
    static func light(_ type: String) -> SIMD3<Float> { display(types[type] ?? 0x2F6A5C) }
}

/// What the player's hand may feel. The strength is from 0 to 1.
enum Feel: Equatable {
    /// The foil gives way a little further.
    case rip(Float)
    case torn, turn, putAway, charge, reveal, hit
    /// Light passes over the foil of a holo.
    case glint(Float)
}

/// Everything on screen besides the pack and its cards, and how the player is looking at it (web/src/opening/world.ts).
struct World {
    var view = Viewport()
    var tilt = Tilt()
    var luck: Luck
    private var sparks: Sparks
    var burst: Picture.Burst?
    var time: Float = 0

    var tint = Colours.neutral, dark: Float = 0, flash: Float = 0
    private var tintNow = Colours.neutral, darkNow: Float = 0

    /// Kicks of the camera, forwards and sideways.
    var punch = Spring(freq: 11, damp: 0.55), shake = Spring(freq: 38, damp: 0.18)
    /// How far a drag has turned things.
    var tiltX = Spring(freq: 13, damp: 0.75), tiltY = Spring(freq: 13, damp: 0.75)
    /// That and the phone's motion together, as of this frame.
    private(set) var lean = SIMD2<Float>()
    private var sweep: Float = 0
    private(set) var light = SIMD2<Float>()
    private var environment = SIMD3<Float>()

    init(seed: UInt64) {
        luck = Luck(state: seed)
        sparks = Sparks(luck: &luck)
    }

    mutating func emit(_ n: Int, _ colour: SIMD3<Float>, _ style: Sparks.Style, _ make: (inout Luck) -> (at: SIMD3<Float>, v: SIMD3<Float>)) {
        sparks.emit(n, colour, style, luck: &luck, make)
    }

    /// Sends light across the cards.
    mutating func sweepLight(_ strength: Float) { sweep = max(sweep, strength) }

    /// Runs before the phase. turnsStudio is how much a tilt turns the reflections too.
    mutating func begin(_ dt: Float, turnsStudio: Float) {
        time += dt
        tilt.step(dt)
        lean = [tiltX.step(dt) + tilt.x, tiltY.step(dt) + tilt.y]
        sweep *= exp(-2.6 * dt)
        light = [tilt.y * 0.7 - sweep * 0.55, -tilt.x * 0.7 + sweep * 0.4]
        environment = [tilt.x * 0.8, tilt.y * 1.1 + lean.y * turnsStudio, 0]
    }

    /// Runs after the phase.
    mutating func finish(_ dt: Float) {
        sparks.step(dt, time: time, tint: tint)
        tintNow = mix(tintNow, tint, ease(2.6, dt))
        flash *= exp(-4.2 * dt)
        darkNow += (dark - darkNow) * ease(6, dt)
        punch.step(dt)
        shake.step(dt)
    }

    /// A frame without the pack and the cards.
    var picture: Picture {
        var p = Picture()
        p.eye = [shake.x * 0.18, 0.2 + shake.x * 0.11, view.distance * (1 - punch.x)]
        p.time = time
        p.light = light
        p.environment = environment
        p.backdrop = .init(tint: tintNow, dark: darkNow, flash: flash, tilt: [lean.y, lean.x])
        p.burst = burst
        p.sparks = sparks.shown
        return p
    }

    /// Lets go of a tilt.
    mutating func release() {
        tiltX.to = 0
        tiltY.to = 0
        // After a full turn, unwind the short way.
        tiltY.x -= (tiltY.x / (.pi * 2)).rounded() * .pi * 2
    }
}
