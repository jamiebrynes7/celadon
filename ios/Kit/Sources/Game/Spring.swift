import Foundation

/// Frame-rate independent approach factor.
func ease(_ rate: Float, _ dt: Float) -> Float { 1 - exp(-rate * dt) }

struct Spring {
    var x: Float = 0, to: Float = 0, v: Float = 0
    var freq: Float, damp: Float

    init(freq: Float, damp: Float) {
        self.freq = freq
        self.damp = damp
    }

    @discardableResult
    mutating func step(_ dt: Float) -> Float {
        // Substeps keep it stable when a frame is dropped.
        let n = max(1, (dt / 0.008).rounded(.up)), h = dt / n
        for _ in 0 ..< Int(n) {
            v += (freq * freq * (to - x) - 2 * damp * freq * v) * h
            x += v * h
        }
        return x
    }

    /// Whether nobody could see it move any more.
    var isResting: Bool { abs(x - to) < 0.001 && abs(v) < 0.01 }

    /// It is where it was going, at once.
    mutating func settle() {
        x = to
        v = 0
    }

    mutating func set(_ x: Float) {
        self.x = x
        to = x
        v = 0
    }
}

/// Always the same numbers after the same seed, so that a scene looks the same each time.
struct Luck: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Float { Float.random(in: 0 ..< 1, using: &self) }
    mutating func between(_ a: Float, _ b: Float) -> Float { a + unit() * (b - a) }
}
