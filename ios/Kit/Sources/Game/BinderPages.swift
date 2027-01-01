import Drawing
import Foundation
import simd

/// Where the pictures come from that are only needed for a while.
struct Gallery {
    /// done hears of those that couldn't be had. It may be called long after they are no longer of use.
    let fetch: (Set<Art>, _ done: @escaping (_ missing: Set<Art>) -> Void) -> Void
    /// These aren't needed here any more, though something else may still need them.
    let forget: (Set<Art>) -> Void
}

/// The pages in a binder (web/src/collection/binder-pages.ts). Only those near the open one have pictures, and only those in view are drawn.
final class BinderPages {
    /// Pages are painted this many ahead, and forgotten once they are further away than that.
    private static let ahead = 1
    /// Seconds until pictures that didn't load are tried again.
    private static let retry: Float = 10
    /// How far apart the pages lie.
    private static let apart: Float = 0.07

    private struct Painted {
        var sheet: Sheet
        /// When to try the pictures that didn't load again.
        var retryAt: Float
        /// A page fades in.
        var ready: Float = 0
    }

    var turning: Turning

    private let world: World, gallery: Gallery
    /// What each page shows, to tell when it has to be painted anew.
    private var sheets: [Sheet] = []
    private var painted: [Int: Painted] = [:], isPainting = false, isGone = false
    /// Follows how many pages are turned, so that none jumps to its new depth.
    private var depth: Float

    static func count(_ info: BinderInfo) -> Int { max(1, (info.pockets.count + BinderSize.perPage - 1) / BinderSize.perPage) }

    init(_ info: BinderInfo, at page: Int, world: World, gallery: Gallery) {
        self.world = world
        self.gallery = gallery
        turning = Turning(pages: BinderPages.count(info), turned: page)
        depth = Float(turning.turned)
        update(info)
    }

    /// The pockets of a page, by their places among all of them.
    static func pockets(of page: Int, in info: BinderInfo) -> Range<Int> {
        let from = page * BinderSize.perPage
        return (from ..< from + BinderSize.perPage).clamped(to: info.pockets.indices)
    }

    func update(_ info: BinderInfo) { sheets = turning.leaves.indices.map { Sheet(info.pockets[BinderPages.pockets(of: $0, in: info)].map(\.print)) } }

    /// The pictures that it has.
    var art: Set<Art> { Set(painted.values.map { .page($0.sheet) }) }

    /// The pages that should have pictures, the ones that show first.
    private var wanted: [Int] {
        let inView = turning.inView, near = inView.lowerBound - BinderPages.ahead ... inView.upperBound + BinderPages.ahead
        return near.clamped(to: 0 ... turning.leaves.count - 1).sorted { (abs($0 - turning.turned), $0) < (abs($1 - turning.turned), $1) }
    }

    /// One page at a time, so that the one that shows never waits for others.
    private func paintNext() {
        let wanted = wanted
        for page in painted.keys where !wanted.contains(page) { if let old = painted.removeValue(forKey: page) { gallery.forget([.page(old.sheet)]) } }
        guard !isPainting, let next = wanted.first(where: { painted[$0]?.sheet != sheets[$0] }) ?? wanted.first(where: { painted[$0].map { $0.retryAt < world.time } ?? false }) else { return }
        let sheet = sheets[next]
        isPainting = true
        gallery.fetch([.page(sheet)]) { [self] missing in
            isPainting = false
            guard !isGone else { return gallery.forget([.page(sheet)]) }
            let before = painted[next]
            painted[next] = Painted(sheet: sheet, retryAt: missing.isEmpty ? .infinity : world.time + BinderPages.retry, ready: before?.ready ?? 0)
            if let before, before.sheet != sheet { gallery.forget([.page(before.sheet)]) }
        }
    }

    /// cover is the angle that the binder is open by.
    func step(_ dt: Float, cover: Float) {
        paintNext()
        turning.carry(cover)
        turning.step(dt)
        depth += (Float(turning.turned) - depth) * ease(8, dt)
        for page in turning.inView { if let ready = painted[page]?.ready { painted[page]?.ready += (1 - ready) * ease(9, dt) } }
    }

    var isResting: Bool { turning.isResting && abs(depth - Float(turning.turned)) < 0.004 && turning.inView.allSatisfy { painted[$0].map { $0.ready > 0.99 } ?? true } }

    /// The binder is back on the shelf.
    func close() {
        isGone = true
        gallery.forget(art)
        painted = [:]
    }

    /// out has the cards that aren't in their pockets, by their place among all of them.
    func picture(without out: Set<Int>) -> [Picture.Collection.Page] {
        let right = shadow(1), left = shadow(-1)
        return turning.inView.map { i in
            let leaf = turning.leaves[i], curve = leaf.curve, first = i * BinderSize.perPage, page = painted[i]
            return .init(
                curve: curve, lift: (depth - Float(i)) * BinderPages.apart, cast: leaf.isMoving ? .zero : curve.tip < .pi / 2 ? right : left,
                art: page.map { .page($0.sheet) }, ready: page?.ready ?? 0, out: Set(out.filter { $0 / BinderSize.perPage == i }.map { $0 - first }),
                showsFront: curve.root < .pi - 0.01, showsBack: curve.tip > 0.01
            )
        }
    }

    /// How far the shadow reaches that turning pages throw to the right (1) or the left (-1), and how strong it is.
    private func shadow(_ side: Float) -> SIMD2<Float> {
        var shadow = SIMD2<Float>.zero
        for leaf in turning.leaves where leaf.isMoving {
            let curve = leaf.curve, angle = (curve.root + curve.tip) / 2, reach = BinderSize.pageW * cos(angle) * side, strength = 0.55 * sin(angle)
            if strength > shadow.y { shadow = [max(reach, 0) + 1.5, strength * (reach > 0 ? 1 : 0.4)] }
        }
        return shadow
    }
}

private extension Pocket {
    var print: Sheet.Pocket {
        .init(number: number, name: name, mark: rarity.mark, card: owned.map { .init(picture: $0.small, mask: $0.mask, colour: Colours.type($0.type), isNew: $0.isNew) })
    }
}
