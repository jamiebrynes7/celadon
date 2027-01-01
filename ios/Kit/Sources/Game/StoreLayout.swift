import Drawing
import Foundation
import simd

/// Where everything hangs in the store, in world units (web/src/store/layout.ts, for an upright screen).
package struct StoreLayout: Equatable {
    /// A pack hangs from the crimp at its top, this far above its middle.
    private static let hang = Size.packH / 2 - 0.3
    /// The room above a pack for its price tag, in the pack's own size.
    static let tagRoom: Float = 3.1
    /// How close the pack comes that the player looks at.
    package static let nearZ: Float = 5
    /// How dark it is behind it.
    package static let nearDark: Float = 0.62
    /// Points that words and buttons take: the header, when the next ticket comes, and the buttons of a pack held near.
    private static let corner: Float = 68, next: Float = 46, offer: Float = 120

    /// The size of a pack on its peg.
    package var s: Float
    /// Between two pegs.
    package var pitch: Float
    /// The height of the pegs. A pack hangs below its own.
    package var peg: Float
    /// How far the last peg is from the first.
    package var length: Float
    /// Where the pack is that the player looks at.
    package var near: HomeLayout.Place

    package init(_ view: Viewport, count: Int) {
        let px = view.points, roof = Viewport.middle + view.h / 2 - view.top / px, ground = Viewport.middle - view.h / 2 + view.bottom / px
        let top = roof - StoreLayout.corner / px, cell = top - ground - StoreLayout.next / px, tall = Size.packH + StoreLayout.tagRoom
        s = min(cell * 0.95 / tall, view.w * 0.6 / Size.packW)
        pitch = Size.packW * s * 1.2
        peg = top - (cell - tall * s) / 2 - StoreLayout.tagRoom * s
        length = Float(max(1, count) - 1) * pitch

        let ceiling = roof - (StoreLayout.corner + 6) / px, floor = ground + StoreLayout.offer / px
        // It is nearer to the camera, so it has to be smaller to fill the same part of the screen.
        let shrink = (view.distance - StoreLayout.nearZ) / view.distance
        near = .init(x: 0, y: Viewport.middle + ((ceiling + floor) / 2 - Viewport.middle) * shrink, s: min((ceiling - floor) * 0.96 / Size.packH, view.w * 0.78 / Size.packW, 1) * shrink)
    }

    /// The wall, as it is turned by root, from this far along it.
    package func wall(_ view: Viewport, on root: float4x4 = matrix_identity_float4x4, scroll: Float) -> Picture.Store.Wall {
        let middle = Viewport.middle
        return .init(
            model: root * Pose(position: [0, middle, Size.wall * s]).matrix, size: [view.w * 1.8, view.h * 1.5],
            scroll: scroll, pitch: pitch, s: s, peg: peg - middle, floor: -view.h / 2
        )
    }

    /// Where the pack is that the player looks at, this far along the wall.
    package func nearPose(at scroll: Float, rotation: SIMD3<Float>) -> Pose {
        Pose(position: [scroll + near.x, near.y, StoreLayout.nearZ], rotation: rotation, scale: near.s)
    }

    /// Where a pack is on a peg, which is this far along the wall, as it swings. turn is how much it is turned besides.
    package func hanging(at x: Float, swing a: Float, turn: Float = 0) -> Pose {
        Pose(position: [x + sin(a) * StoreLayout.hang * s, peg - cos(a) * StoreLayout.hang * s, 0], rotation: [0.02, a * 0.9 + turn, a], scale: s)
    }
}
