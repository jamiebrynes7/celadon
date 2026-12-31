import Drawing
import Foundation
import simd

/// One pool of dust and sparks (Sparks in web/src/gl/stage.ts).
struct Sparks {
    static let count = 260
    static let dust = 46
    private struct Item {
        var v = SIMD3<Float>(), life: Float = 0, span: Float = 1, size: Float = 0, drag: Float = 0, fall: Float = 0
        var colour = SIMD3<Float>(1, 1, 1), seed: Float, isPulled = false
    }
    struct Style {
        var size: Float = 0.5, span: Float = 0.9, drag: Float = 2, fall: Float = 6
        /// Pulled to where step says, also while that moves. It goes out there.
        var isPulled = false
    }

    private(set) var shown = [Picture.Spark](repeating: .init(), count: count)
    private var items: [Item] = []
    private var next = dust

    init(luck: inout Luck) {
        for _ in 0 ..< Sparks.count { items.append(Item(seed: luck.unit() * 9)) }
        for i in 0 ..< Sparks.dust { shown[i].place = [luck.between(-9, 9), luck.between(-9, 9), luck.between(-7, 5), 0] }
    }

    /// There is nothing but dust.
    var isResting: Bool { !items.dropFirst(Sparks.dust).contains { $0.life > 0 } }

    mutating func emit(_ n: Int, _ colour: SIMD3<Float>, _ style: Style = Style(), luck: inout Luck, _ make: (inout Luck) -> (at: SIMD3<Float>, v: SIMD3<Float>)) {
        for _ in 0 ..< n {
            let i = next
            next = i + 1 < Sparks.count ? i + 1 : Sparks.dust
            let (at, v) = make(&luck), white = luck.unit() * 0.6
            shown[i].place = SIMD4(at, 0)
            items[i].v = v
            items[i].span = style.span * luck.between(0.5, 1.2)
            items[i].life = items[i].span
            items[i].size = style.size * luck.between(0.4, 1.4)
            items[i].drag = style.drag
            items[i].fall = style.fall
            items[i].isPulled = style.isPulled
            items[i].colour = mix(colour, [1, 1, 1], white)
        }
    }

    mutating func step(_ dt: Float, time: Float, tint: SIMD3<Float>, pull: SIMD3<Float>) {
        for i in 0 ..< Sparks.count {
            let it = items[i]
            var p = shown[i].place
            if i < Sparks.dust {
                p.x += sin(time * 0.3 + it.seed) * 0.12 * dt
                p.y += (0.10 + it.seed * 0.02) * dt
                if p.y > 9 { p.y = -9 }
                p.w = 0.22 + it.seed * 0.025
                shown[i] = .init(place: p, colour: SIMD4((tint + [0.5, 0.5, 0.4]) * (0.5 + 0.5 * sin(time * 0.9 + it.seed * 7)) * 0.30, 0))
                continue
            }
            guard it.life > 0 else { shown[i].place.w = 0; continue }
            items[i].life -= dt
            items[i].v *= exp(-it.drag * dt)
            items[i].v.y -= it.fall * dt
            if it.isPulled {
                let way = pull - SIMD3(p.x, p.y, p.z), far = length(way) + 0.02
                items[i].v += way / far * 21 * dt
                if far < 0.5 { items[i].life = 0 }
            }
            p += SIMD4(items[i].v * dt, 0)
            let a = max(0, items[i].life / it.span), k = min(1, a * 1.8) * (0.7 + 0.3 * sin(time * 30 + it.seed * 9))
            p.w = it.size * (0.5 + 0.5 * a)
            shown[i] = .init(place: p, colour: SIMD4(it.colour * k, 0))
        }
    }
}
