import Foundation
import simd

/// How a page of a binder bends between its rings and its outer edge. The finger and the renderer both go by it, so the edge that is
/// drawn stays under the finger. Angles are 0 on the right and π on the left.
public struct PageCurve: Equatable, Sendable {
    private static let steps = 12

    /// The angles at the rings and at the outer edge, and how much further that edge is at the top than halfway down.
    public var root: Float, tip: Float, twist: Float

    public init(root: Float, tip: Float, twist: Float = 0) {
        self.root = root
        self.tip = tip
        self.twist = twist
    }

    /// The angle at a part of the way from the rings, at 0, to the outer edge, at 1.
    private func bent(_ at: Float) -> Float { root + (tip - root) * at * at.squareRoot() }

    /// How far to the right the outer edge is halfway down, in widths of the page.
    public var edge: Float {
        (0 ..< PageCurve.steps).reduce(0) { $0 + cos(bent((Float($1) + 0.5) / Float(PageCurve.steps))) } / Float(PageCurve.steps)
    }

    /// The angle at a distance from the page's inner edge and a height from its middle.
    public func angle(_ along: Float, _ y: Float) -> Float {
        let part = along / BinderSize.pageW
        return clamp(bent(part) + twist * part * y / (BinderSize.pageH / 2), 0, .pi)
    }

    /// Where that point of the page is, from the middle of the rings.
    public func place(_ along: Float, _ y: Float) -> SIMD3<Float> {
        var at = BinderSize.gutter * SIMD2(cos(root), sin(root))
        let step = along / Float(PageCurve.steps)
        for i in 0 ..< PageCurve.steps {
            let a = angle((Float(i) + 0.5) * step, y)
            at += SIMD2(cos(a), sin(a)) * step
        }
        return [at.x, y, at.y]
    }
}
