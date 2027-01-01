import Drawing
import Foundation

/// A page on its rings (Leaf in web/src/collection/turning.ts). Its angles are 0 on the right and π on the left. It's turned by its
/// outer edge, and the side at the rings stays behind, so it bends.
struct Leaf {
    /// How quickly the outer edge follows, in a hand and by itself.
    static let held: Float = 24, loose: Float = 6.2
    /// How far the side at the rings stays behind halfway, in radians. More than 1 would push it through the pages below.
    private static let curled: Float = 1
    /// How much further the corner in the hand is than the other one.
    private static let twisted: Float = 0.34
    /// The corner that a page is turned by if no finger holds it, from -1 at the bottom to 1 at the top.
    private static let corner: Float = -0.6

    private(set) var tip = Spring(freq: Leaf.loose, damp: 1)
    /// 1 while it's turned to the left, and -1 to the right.
    private var curl = Spring(freq: 9, damp: 1)
    private var corner = Spring(freq: 9, damp: 1)
    /// The cover carries it, so it's not up by itself.
    private(set) var isCarried = true

    init() {
        curl.set(1)
        corner.set(Leaf.corner)
    }

    private static func root(_ tip: Float, curl: Float) -> Float { tip - curl * curled * sin(tip) }

    /// The angle that puts the outer edge this far to the right, in widths of the page.
    static func tip(for edge: Float) -> Float {
        var low: Float = 0, high = Float.pi
        for _ in 0 ..< 24 {
            let middle = (low + high) / 2
            if PageCurve(root: root(middle, curl: 1), tip: middle).edge > edge { low = middle } else { high = middle }
        }
        return (low + high) / 2
    }

    /// Whether it's off the pages below it, also while a finger holds it still.
    var isMoving: Bool { abs(tip.x - tip.to) > 0.002 || abs(tip.v) > 0.01 || (!isCarried && tip.to > 0 && tip.to < .pi) }

    var curve: PageCurve {
        PageCurve(root: clamp(Leaf.root(tip.x, curl: curl.x), 0, .pi), tip: tip.x, twist: Leaf.twisted * curl.x * corner.x * sin(tip.x))
    }

    /// curl is which way it bends, or the way that it goes, and corner the height that it's held at.
    mutating func aim(_ angle: Float, freq: Float = Leaf.loose, curl way: Float? = nil, corner height: Float? = nil) {
        let isResting = !isMoving, way = way ?? (angle > tip.x ? 1 : angle < tip.x ? -1 : 0)
        isCarried = false
        tip.to = angle
        tip.freq = freq
        if way != 0 { curl.to = way }
        if let height { corner.to = height } else if isResting { corner.to = Leaf.corner }
        // Neither shows while the page lies flat.
        if isResting {
            curl.set(curl.to)
            corner.set(corner.to)
        }
    }

    mutating func set(_ angle: Float) {
        isCarried = true
        tip.set(angle)
    }

    mutating func step(_ dt: Float) {
        tip.step(dt)
        curl.step(dt)
        corner.step(dt)
        // The other pages are in the way.
        guard tip.x < 0 || tip.x > .pi else { return }
        tip.x = clamp(tip.x, 0, .pi)
        tip.v = 0
    }
}

/// The pages of an open binder. Several can be on their way at once.
struct Turning {
    /// How far a page that can't be turned lifts when it's pulled.
    private static let give: Float = 0.3
    /// A page that would get this far by itself is turned when it's let go, in radians from where it lay.
    private static let enough: Float = 1.35

    /// The finger. It has a page once it's clear which way it goes.
    private struct Grip { var height: Float, leaf: (i: Int, isForward: Bool)? = nil }

    private(set) var leaves: [Leaf]
    /// How many lie on the left, or are on their way there, which is also the page that shows.
    private(set) var turned: Int
    private var grip: Grip?

    /// There is at least one.
    init(pages: Int, turned: Int) {
        leaves = Array(repeating: Leaf(), count: max(1, pages))
        self.turned = clamp(turned, to: leaves.count)
        settle()
    }

    private func rest(_ leaf: Int) -> Float { leaf < turned ? .pi : 0 }

    /// The last one is never turned, as there is nothing behind it to see.
    private var last: Int { leaves.count - 1 }
    var hasBack: Bool { turned > 0 }
    var hasMore: Bool { turned < last }

    /// Returns whether that turns anything.
    @discardableResult
    mutating func go(to page: Int) -> Bool {
        let before = turned
        turned = clamp(page, to: leaves.count)
        for i in leaves.indices { leaves[i].aim(rest(i)) }
        return turned != before
    }

    /// Lays every page down at once, also one that a finger holds. That finger no longer does anything.
    mutating func settle() {
        grip = nil
        for i in leaves.indices { leaves[i].set(rest(i)) }
    }

    /// The turned pages lie on the cover, which is open by this angle, until someone turns them.
    mutating func carry(_ angle: Float) {
        for i in leaves.indices where leaves[i].isCarried { leaves[i].set(min(rest(i), angle)) }
    }

    /// A finger takes hold, at a height from -1 at the bottom to 1 at the top. The page it turns depends on which way it goes.
    mutating func grab(_ height: Float) { grip = Grip(height: height) }

    /// The finger went this far, in widths of the page. The outer edge goes along with it.
    mutating func drag(_ across: Float) {
        guard let grip else { return }
        if grip.leaf == nil {
            let isForward = across < 0, i = isForward ? turned : turned - 1
            guard across != 0, leaves.indices.contains(i) else { return }
            self.grip?.leaf = (i, isForward)
        }
        guard let (i, isForward) = self.grip?.leaf else { return }
        let went = max(0, isForward ? -across : across), angle = i < last ? Leaf.tip(for: 1 - min(2, went)) : Turning.give * tanh(went * 1.5)
        leaves[i].aim(isForward ? angle : .pi - angle, freq: Leaf.held, curl: isForward ? 1 : -1, corner: grip.height)
    }

    /// Returns whether a page was turned.
    mutating func release(isCancelled: Bool) -> Bool {
        defer { grip = nil }
        guard let (i, isForward) = grip?.leaf else { return false }
        let tip = leaves[i].tip, reach = tip.x + tip.v * 0.16
        let isTurned = !isCancelled && i < last && (isForward ? reach : .pi - reach) > Turning.enough
        return go(to: turned + (isTurned ? (isForward ? 1 : -1) : 0))
    }

    /// The pages that can be seen at least in part.
    var inView: ClosedRange<Int> {
        var from = turned - 1, to = turned
        // What is below shows while a page is up.
        for (i, leaf) in leaves.enumerated() where leaf.isMoving { (from, to) = (min(from, i - 1), max(to, i + 1)) }
        return max(0, from) ... min(last, to)
    }

    var isResting: Bool { grip == nil && !leaves.contains(where: \.isMoving) }

    mutating func step(_ dt: Float) { for i in leaves.indices { leaves[i].step(dt) } }
}

/// The nearest page that there is.
private func clamp(_ page: Int, to count: Int) -> Int { min(count - 1, max(0, page)) }
