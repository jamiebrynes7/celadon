import simd

/// The size of a sealed wrapper and of a card, in world units.
enum Size {
    static let packW: Float = 7, packH: Float = 11.6
    static let cardW: Float = 6.3, cardH: Float = 8.8, cardT: Float = 0.05
    static let cardRadius: Float = 0.3
}

func clamp(_ x: Float, _ a: Float, _ b: Float) -> Float { min(b, max(a, x)) }
func lerp(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = clamp((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)
}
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

/// Where something is and how it is turned, by Euler angles in Three.js's order XYZ.
struct Pose {
    var position = SIMD3<Float>(), rotation = SIMD3<Float>(), scale: Float = 1

    var matrix: float4x4 {
        var m = turning(rotation)
        for i in 0 ..< 3 { m[i] *= scale }
        m[3] = SIMD4(position, 1)
        return m
    }
}

func turning(_ r: SIMD3<Float>) -> float4x4 {
    let a = cos(r.x), b = sin(r.x), c = cos(r.y), d = sin(r.y), e = cos(r.z), f = sin(r.z)
    return float4x4(columns: (
        [c * e, a * f + b * e * d, b * f - a * e * d, 0],
        [-c * f, a * e - b * f * d, b * e + a * f * d, 0],
        [d, -b * c, a * c, 0],
        [0, 0, 0, 1]
    ))
}

extension SIMD3 where Scalar == Float {
    func turned(by r: SIMD3<Float>) -> SIMD3<Float> {
        let p = turning(r) * SIMD4(self, 0)
        return SIMD3(p.x, p.y, p.z)
    }
}

/// Metal's depth goes from 0 to 1, where WebGL's starts at -1.
func perspective(fov: Float, aspect: Float, near: Float, far: Float) -> float4x4 {
    let y = 1 / tan(fov / 2)
    return float4x4(columns: ([y / aspect, 0, 0, 0], [0, y, 0, 0], [0, 0, far / (near - far), -1], [0, 0, far * near / (near - far), 0]))
}

/// A colour as the display takes it, such as #2f6a5c.
func display(_ hex: UInt32) -> SIMD3<Float> {
    SIMD3(Float(hex >> 16 & 255), Float(hex >> 8 & 255), Float(hex & 255)) / 255
}
func linear(_ c: SIMD3<Float>) -> SIMD3<Float> {
    func one(_ x: Float) -> Float { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
    return SIMD3(one(c.x), one(c.y), one(c.z))
}
func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> { a + (b - a) * t }
