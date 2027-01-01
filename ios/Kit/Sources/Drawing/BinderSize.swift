import simd

/// A binder in the size of the cards in it (web/src/collection/layout.ts). Its origin is between the rings, at the depth of the pages.
/// Shaders.metal repeats what it needs of a page and the boards, so change both together.
public enum BinderSize {
    public static let columns = 3, rows = 3, perPage = columns * rows
    /// A pocket, and the margins of a page: the strip with the holes, the outer edge, and top and bottom.
    public static let cellW: Float = 6.9, cellH: Float = 9.4, strip: Float = 1.7, outer: Float = 0.45, rim: Float = 0.45
    public static let pageW = strip + Float(columns) * cellW + outer, pageH = Float(rows) * cellH + 2 * rim
    /// From the middle of the rings to the edge of a page.
    public static let gutter: Float = 0.35
    /// The covers and the spine: the spine's width while the binder is closed, and once it lies open.
    public static let coverW = pageW + 1, coverH = pageH + 3.3, board: Float = 0.5, spine: Float = 7.4, spineOpen: Float = 3.4
    /// How much of an open cover shows beside its page.
    public static let side = spineOpen / 2 + coverW - gutter - pageW
    /// How far the back cover is behind the pages.
    public static let below: Float = 1.3
    /// The heights of the rings, from the middle of the page.
    public static let holes: [Float] = [pageH * 0.36, 0, -pageH * 0.36]
    /// How large the tick over a complete binder is.
    public static let tick: Float = 4
    /// How thick a board of the bookcase is and how deep, and how far the binders stand from its front edge, in world units.
    public static let plank: Float = 0.42, depth: Float = 5.4, inset: Float = 0.5

    /// The middle of a pocket, from the middle of the rings.
    public static func pocket(_ i: Int) -> SIMD2<Float> {
        [gutter + strip + (Float(i % columns) + 0.5) * cellW, pageH / 2 - rim - (Float(i / columns) + 0.5) * cellH]
    }
}

/// How the parts of a binder lie that is open so far: from 0, closed, to 1, flat open (Binder.set in web/src/collection/binder.ts).
/// Its back cover lies still, and the spine and the front cover turn around their hinges, each by a quarter.
public struct Hinges: Equatable, Sendable {
    /// A spine gets narrower while the binder opens.
    public let wide: Float
    /// Where the back cover and the spine begin. The front cover is on the spine, and begins at its far edge.
    public let back: Pose, spine: Pose, front: Pose
    /// The rings are on the spine, so the pages move aside by this much as that lies down.
    public let aside: Float
    /// The pages are still pressed together.
    public let isShut: Bool
    /// The angle of the front cover, which is 0 while it's closed and π once it lies open.
    public let angle: Float

    public init(opened: Float) {
        // The front cover starts, and the spine follows it down.
        let lid = smooth(0, 0.8, opened), fall = smooth(0.25, 1, opened), low = -BinderSize.below - BinderSize.board / 2
        wide = BinderSize.spine + (BinderSize.spineOpen - BinderSize.spine) * smooth(0.1, 0.8, opened)
        back = Pose(position: [wide / 2, 0, low])
        // It stands up from its hinge, and lies to the left of it in the end.
        spine = Pose(position: [wide / 2, 0, low], rotation: [0, -.pi / 2 - fall * .pi / 2, 0])
        front = Pose(position: [wide, 0, 0], rotation: [0, .pi / 2 - lid * .pi / 2, 0])
        aside = (BinderSize.spine / 2 + 0.9) * (1 - smooth(0.05, 0.75, opened))
        isShut = opened < 0.3
        angle = -(spine.rotation.y + front.rotation.y)
    }
}
