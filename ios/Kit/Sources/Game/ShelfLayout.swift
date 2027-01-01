import Drawing
import Foundation
import simd

/// Where the binders stand, on two boards, in world units (layOutShelf in web/src/collection/layout.ts, for an upright screen).
package struct ShelfLayout: Equatable {
    /// Points that the header takes, and the air above the tabs.
    private static let corner: Float = 78, air: Float = 14
    private static let rows = 2

    /// The size of a binder.
    package var s: Float
    package var pitch: Float
    /// The middle of each spine.
    package var spines: [SIMD2<Float>]
    /// The top of each board.
    package var boards: [Float]

    package init(_ view: Viewport, count: Int) {
        let px = view.points, perRow = (max(1, count) + ShelfLayout.rows - 1) / ShelfLayout.rows
        let top = Viewport.middle + view.h / 2 - (view.top + ShelfLayout.corner) / px, bottom = Viewport.middle - view.h / 2 + (view.bottom + ShelfLayout.air) / px
        let cell = (top - bottom) / Float(ShelfLayout.rows)
        s = min((cell - BinderSize.plank) * 0.9 / BinderSize.coverH, view.w * 0.95 / (Float(perRow) * BinderSize.spine * 1.05), 10 / BinderSize.coverH)
        // They stand a little apart if there is room.
        pitch = min(view.w * 0.94 / Float(perRow), BinderSize.spine * s * 1.12)
        boards = (1 ... ShelfLayout.rows).map { top - cell * Float($0) + BinderSize.plank }
        let (pitch, tall, boards) = (pitch, BinderSize.coverH * s, boards)
        spines = (0 ..< count).map { [(Float($0 % perRow) - Float(perRow - 1) / 2) * pitch, boards[$0 / perRow] + tall / 2] }
    }

    /// Where a binder stands that has the middle of its spine at a point.
    package func standing(at spine: SIMD3<Float>, rolled: Float = 0) -> Pose {
        Pose(
            position: spine + [-(BinderSize.spine / 2 - BinderSize.below - BinderSize.board / 2) * s, 0, (BinderSize.spine / 2 - BinderSize.board / 2) * s],
            rotation: [0, .pi / 2, rolled], scale: s
        )
    }
}
