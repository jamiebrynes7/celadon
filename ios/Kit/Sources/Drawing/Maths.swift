import simd

public func clamp(_ x: Float, _ a: Float, _ b: Float) -> Float { min(b, max(a, x)) }
public func lerp(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
public func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = clamp((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)
}

/// Where something is and how it is turned, by Euler angles in Three.js's order XYZ.
public struct Pose: Equatable, Sendable {
    public var position: SIMD3<Float>, rotation: SIMD3<Float>, scale: Float

    public init(position: SIMD3<Float> = .zero, rotation: SIMD3<Float> = .zero, scale: Float = 1) {
        self.position = position
        self.rotation = rotation
        self.scale = scale
    }

    public var matrix: float4x4 {
        var m = turning(rotation)
        for i in 0 ..< 3 { m[i] *= scale }
        m[3] = SIMD4(position, 1)
        return m
    }
}

public func turning(_ r: SIMD3<Float>) -> float4x4 {
    let a = cos(r.x), b = sin(r.x), c = cos(r.y), d = sin(r.y), e = cos(r.z), f = sin(r.z)
    return float4x4(columns: (
        [c * e, a * f + b * e * d, b * f - a * e * d, 0],
        [-c * f, a * e - b * f * d, b * e + a * f * d, 0],
        [d, -b * c, a * c, 0],
        [0, 0, 0, 1]
    ))
}

public extension SIMD3 where Scalar == Float {
    func turned(by r: SIMD3<Float>) -> SIMD3<Float> {
        let p = turning(r) * SIMD4(self, 0)
        return SIMD3(p.x, p.y, p.z)
    }
}

/// A colour as the display takes it, such as 0x2f6a5c.
public func display(_ hex: UInt32) -> SIMD3<Float> {
    SIMD3(Float(hex >> 16 & 255), Float(hex >> 8 & 255), Float(hex & 255)) / 255
}
public func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> { a + (b - a) * t }
