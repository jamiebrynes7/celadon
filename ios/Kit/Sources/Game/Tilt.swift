import Drawing
import Foundation
import simd

/// The phone's tilt relative to how it is being held, in radians (web/src/motion.ts).
struct Tilt {
    private(set) var x: Float = 0, y: Float = 0
    private struct Held { var p: Float, r: Float }
    private var raw: Held?, rest: Held?, last: Held?
    private var speed: Float = 0, moved: Double = 0, sampled: Double = 0

    /// Which way is down in the phone's axes, as Core Motion gives it, and when that was, in seconds.
    mutating func follow(gravity g: SIMD3<Float>, at time: Double) {
        guard time != sampled else { return }
        // The browser's angles describe the way up, which is the other way round in y and z.
        let now = Held(p: atan2(-g.y, -g.z), r: asin(clamp(g.x, -1, 1)))
        // The sensor and the screen keep times of their own. So the speed is measured between samples, not between frames.
        if sampled > 0, time > sampled { moved = time - sampled }
        sampled = time
        last = raw
        raw = now
        if rest == nil { rest = now }
        if let last, let rest, moved > 0 {
            let v = hypot(wrap(now.p - last.p), (now.r - last.r) * gain(rest)) / max(Float(moved), 0.004)
            speed += (v - speed) * ease(v > speed ? 30 : 4, Float(moved))
        }
    }

    /// The tilt goes back to straight on, and stays there.
    mutating func stop() {
        let (x, y) = (x, y)
        self = Tilt()
        self.x = x
        self.y = y
    }

    /// Makes the way the phone is held right now the straight-on view.
    mutating func centre() { if let raw { rest = raw } }

    private func wrap(_ x: Float) -> Float { atan2(sin(x), cos(x)) }
    /// The more upright the phone, the less of a sideways turn gravity shows; this makes up for it.
    private func gain(_ rest: Held) -> Float { 1 / max(0.5, cos(rest.p)) }

    mutating func step(_ dt: Float) {
        let s = ease(14, dt), most: Float = 0.55
        guard let raw, var rest else {
            x -= x * s
            y -= y * s
            return
        }
        let gain = gain(rest)
        // However the phone is held, holding it still means "straight on": the centre moves to the current pose within
        // about a second of rest, and hardly at all while it is moving.
        let follow = ease(2.4 - 2.25 * smooth(0.12, 0.45, speed), dt)
        rest.p += wrap(raw.p - rest.p) * follow
        rest.r += (raw.r - rest.r) * follow
        var dp = wrap(raw.p - rest.p), dr = (raw.r - rest.r) * gain
        // Past the limit the centre is dragged along, so turning back responds at once.
        if abs(dp) > most { dp = dp < 0 ? -most : most; rest.p = raw.p - dp }
        if abs(dr) > most { dr = dr < 0 ? -most : most; rest.r = raw.r - dr / gain }
        self.rest = rest
        x += (dp - x) * s
        y += (dr - y) * s
    }
}
