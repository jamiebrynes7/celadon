import simd

/// The screen, in points, and what the camera sees at the cards' distance, in world units.
public struct Viewport: Equatable, Sendable {
    /// The height that the camera looks from, and so that of the middle of the screen.
    public static let middle: Float = 0.2
    public static let fov: Float = 28 * .pi / 180
    private static let slope = tan(fov / 2)

    public var width: Float, height: Float
    /// What is covered at the edges: by the status bar at the top, and by the home bar or the tabs at the bottom.
    public var top: Float, bottom: Float

    public init(width: Float = 402, height: Float = 874, top: Float = 62, bottom: Float = 34) {
        self.width = width
        self.height = height
        self.top = top
        self.bottom = bottom
    }

    public var aspect: Float { width / height }
    /// Of the camera from the cards.
    public var distance: Float { max(15.6 / 2 / Viewport.slope, 8.9 / 2 / Viewport.slope / aspect) }
    public var h: Float { 2 * distance * Viewport.slope }
    public var w: Float { h * aspect }
    /// Points of the screen per unit.
    public var points: Float { height / h }

    /// How large a point sprite of size 1 is at a distance of 1, for a picture of this many pixels.
    public static func pointScale(pixels: Float) -> Float { pixels / (2 * slope) }

    /// The point at the cards' distance under a point of the screen.
    public func at(_ x: Float, _ y: Float) -> SIMD2<Float> {
        [(x - width / 2) / points, (height / 2 - y) / points + Viewport.middle]
    }

    /// The point of the screen over a point at the cards' distance.
    public func onScreen(_ p: SIMD2<Float>) -> SIMD2<Float> {
        [width / 2 + p.x * points, height / 2 - (p.y - Viewport.middle) * points]
    }
}
