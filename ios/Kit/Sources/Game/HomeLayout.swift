import Drawing

/// Where everything lies on the table, in world units (web/src/home/layout.ts, for an upright screen).
package struct HomeLayout: Equatable {
    package struct Place: Equatable {
        package var x: Float, y: Float
        /// How large a pack is there.
        package var s: Float
    }
    package struct Region: Equatable { package var x: Float, y: Float, w: Float, h: Float }

    /// How far each half-open pack sticks out from behind the one before it, in widths. Up to mostTorn are shown.
    static let fan: Float = 0.22, mostTorn = 3
    /// The least room between two places, in widths of a pack.
    private static let gap: Float = 0.22
    /// Points that the name below a pack takes, that the header takes, and that and the words below it.
    private static let name: Float = 46, header: Float = 66, words: Float = 108

    /// The ball's middle and radius, and how large a pack is that is held over it.
    package var ball: Place, radius: Float
    /// One for each set. Without packs, the first is where they would be.
    package var piles: [Place]
    /// The middle of the half-open packs.
    package var halfOpen: Place
    /// What all the packs take up.
    package var packs: Region
    /// How far the packs can be scrolled to the left, which is 0 if all of them fit.
    package var overflow: Float
    /// Where new packs come from.
    package var exit: SIMD2<Float>

    /// Places the ball in the middle, and the packs in one row below it.
    package init(_ view: Viewport, piles: Int, hasHalfOpen: Bool) {
        let px = view.points, ceiling = Viewport.middle + view.h / 2 - view.top / px
        // The names below the packs are part of their row.
        let top = ceiling - HomeLayout.words / px, bottom = Viewport.middle - view.h / 2 + (view.bottom + 8) / px
        let shelf = clamp((top - bottom) * 0.37, 3.4, 6.4)
        packs = Region(x: 0, y: bottom + shelf / 2, w: min(view.w - 0.7, 15), h: shelf)
        exit = [0, -shelf - 4]

        // The ball is as large as it can be. Its halves have to stay below the header when they open, and above the packs.
        // While it's shut there are words above it.
        let floor = bottom + shelf + 0.1, under = ceiling - HomeLayout.header / px, open = 1 + Size.travel
        radius = min((under - floor) / (2 * open), (top - floor) / (1 + open), min(view.w / 2 - 0.35, 5.2))
        ball = Place(x: 0, y: (floor + open * radius + min(under - open * radius, top - radius)) / 2, s: radius * 1.36 / Size.packH)

        // What each pile and the half-open packs take side by side, in widths of a pack.
        var widths = [Float](repeating: 1 + HomeLayout.gap, count: max(1, piles))
        if hasHalfOpen { widths.append(1 + Float(HomeLayout.mostTorn - 1) * HomeLayout.fan + HomeLayout.gap) }
        let all = widths.reduce(0, +) * Size.packW, full = min((packs.h - HomeLayout.name / px) / (Size.packH * 1.1), 0.46), fitting = packs.w / all
        // The row scrolls if it would only fit with much smaller packs.
        let s = fitting < full * 0.85 ? full : min(full, fitting)
        overflow = max(0, all * s - packs.w - 1e-5)
        // What is left over goes between them, up to a point. If they are too wide, they start at the left edge.
        let unit = Size.packW * s * clamp(packs.w / (all * s), 1, 1.35), y = packs.y + HomeLayout.name / px / 2
        var left = packs.x - min(packs.w, all / Size.packW * unit) / 2
        var places = widths.map { width in
            defer { left += width * unit }
            return Place(x: left + width * unit / 2, y: y, s: s)
        }
        halfOpen = hasHalfOpen ? places.removeLast() : places[0]
        self.piles = places
    }

    /// The same with the packs moved along.
    func scrolled(by x: Float) -> HomeLayout {
        var moved = self
        for i in moved.piles.indices { moved.piles[i].x -= x }
        moved.halfOpen.x -= x
        return moved
    }
}
