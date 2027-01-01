import Drawing
import Foundation
import simd

/// Where the open binder lies, and a card out of it, in world units (layOutBinder in web/src/collection/layout.ts, for an upright screen).
package struct BinderLayout: Equatable {
    /// Points for how many cards there are above the pages, the air above the tabs, and the words above and below a card that is held up.
    private static let count: Float = 112, air: Float = 10, name: Float = 128, facts: Float = 88
    /// How close a card comes, and how far what darkens everything behind it is in front of the rings.
    static let nearZ: Float = 5, veilZ: Float = 0.75

    package var s: Float
    /// The middle of the rings.
    package var middle: SIMD2<Float>
    /// How far the middle of the pages is above that of the covers, in the binder's own size.
    package var raise: Float
    /// The arrows that turn a page, below it, in the binder's own size.
    package var arrows: [SIMD2<Float>]
    /// Where a card is held up.
    package var near: HomeLayout.Place

    package init(_ view: Viewport) {
        let px = view.points, roof = Viewport.middle + view.h / 2 - view.top / px, ground = Viewport.middle - view.h / 2 + view.bottom / px
        let top = roof - BinderLayout.count / px, bottom = ground + BinderLayout.air / px, page = BinderSize.gutter + BinderSize.pageW
        raise = 0.8
        let upper = raise + BinderSize.pageH / 2, lower = BinderSize.coverH / 2
        s = min((top - bottom) / (upper + lower), view.w / (page + 0.75))
        middle = [-page * s / 2 + 0.12 * s, (top + bottom) / 2 - (upper - lower) * s / 2]
        let level = (raise - BinderSize.pageH / 2 - BinderSize.coverH / 2) / 2
        arrows = [[BinderSize.spineOpen / 2 + 1, level], [page - 1, level]]

        let ceiling = roof - BinderLayout.name / px, floor = ground + BinderLayout.facts / px
        // It is nearer to the camera, so it has to be smaller to fill the same part of the screen.
        let shrink = (view.distance - BinderLayout.nearZ) / view.distance
        near = .init(x: 0, y: Viewport.middle + ((ceiling + floor) / 2 - Viewport.middle) * shrink, s: min((ceiling - floor) / Size.cardH, view.w * 0.82 / Size.cardW, 1) * shrink)
    }

    /// Where a card lies in its pocket.
    package func lying(_ pocket: Int) -> HomeLayout.Place {
        let at = BinderSize.pocket(pocket)
        return .init(x: middle.x + at.x * s, y: middle.y + (raise + at.y) * s, s: s)
    }

    /// The pocket under a point, which may miss its card by a little.
    package func pocket(under p: SIMD2<Float>) -> Int? {
        (0 ..< BinderSize.perPage).first {
            let at = lying($0)
            return abs(p.x - at.x) < BinderSize.cellW * s / 2 && abs(p.y - at.y) < BinderSize.cellH * s / 2
        }
    }

    package func arrow(_ i: Int) -> SIMD2<Float> { middle + arrows[i] * s }
}
