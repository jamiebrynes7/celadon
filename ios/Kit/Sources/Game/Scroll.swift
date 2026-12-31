import Drawing
import Foundation

/// Where along a row the player looks (web/src/scroll.ts). It follows the finger, coasts after a flick, and gives a little at its ends.
struct Scroll {
    /// How far ahead a flick aims, in seconds of its speed.
    private static let coast: Float = 0.32
    /// How far the row gives when it's pulled past its end.
    private static let give: Float = 2.2

    private var spring = Spring(freq: 6.5, damp: 1)
    private var most: Float = 0
    /// Where the finger holds it, while it does.
    private var held: (from: Float, at: Float)?

    mutating func bound(_ most: Float) {
        guard most != self.most else { return }
        // Keeps the same part of the row in view.
        let part = self.most > 0 ? spring.to / self.most : 0
        self.most = most
        spring.set(clamp(part * most, 0, most))
    }

    var x: Float { spring.x }
    var speed: Float { spring.v }
    var isResting: Bool { held == nil && abs(spring.to - spring.x) < 0.002 && abs(spring.v) < 0.01 }

    mutating func grab() { held = (spring.x, spring.x) }

    /// The finger is this far from where it took hold.
    mutating func drag(_ dx: Float) {
        guard let from = held?.from else { return }
        let to = from - dx, over = to - clamp(to, 0, most)
        held?.at = to - over + Scroll.give * tanh(over / (Scroll.give * 2))
    }

    mutating func release() {
        guard held != nil else { return }
        held = nil
        go(to: spring.x + spring.v * Scroll.coast)
    }

    mutating func go(to x: Float) { spring.to = clamp(x, 0, most) }

    mutating func step(_ dt: Float) {
        guard let held else {
            spring.step(dt)
            return
        }
        // The speed is smoothed, because touches don't come in time with the frames.
        let before = spring.x
        spring.x += (held.at - before) * ease(45, dt)
        spring.v += ((spring.x - before) / max(dt, 0.004) - spring.v) * ease(25, dt)
        spring.to = spring.x
    }
}
