import simd

/// One finger from touching the screen to leaving it (web/src/gestures.ts). Points of the screen, and seconds.
struct Press {
    struct Point { var x: Float, y: Float, t: Double }
    enum Outcome: Equatable {
        case tap, drag
        /// Speeds are in points per second.
        case flick(direction: Float, vx: Float, vy: Float)
    }

    private(set) var dx: Float = 0, dy: Float = 0
    private let start: Point
    private var trail: [Point], furthest: Float = 0

    init(_ start: Point) {
        self.start = start
        trail = [start]
    }

    mutating func move(_ p: Point) {
        dx = p.x - start.x
        dy = p.y - start.y
        furthest = max(furthest, hypot(dx, dy))
        trail.append(p)
        // One point from before the last 90 ms stays, because a slow frame can leave no other to measure from.
        while trail.count > 2, p.t - trail[1].t > 0.09 { trail.removeFirst() }
    }

    /// Only lifting the finger tells a flick from a drag, so a drag follows the finger from its first point.
    mutating func lift(_ p: Point) -> Outcome {
        move(p)
        let ms = Float((p.t - start.t) * 1000)
        if furthest < 10, ms < 350 { return .tap }
        let isSideways = abs(dx) > 40 && abs(dx) > abs(dy) * 1.3
        let from = trail[0], speed = abs(p.x - from.x) / max(8, Float((p.t - from.t) * 1000))
        if ms < 260, isSideways, speed > 0.25 { return .flick(direction: dx > 0 ? 1 : -1, vx: dx / ms * 1000, vy: dy / ms * 1000) }
        return .drag
    }
}
