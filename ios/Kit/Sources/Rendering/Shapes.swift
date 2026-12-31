import Drawing
import simd

/// The meshes, as in web/src/gl/card.ts and pack.ts.
enum Shapes {
    typealias Shape = (vertices: [SIMD4<Float>], indices: [UInt16])

    /// Two vectors per vertex: its position and its uv. 14 columns, because a card bends sideways only.
    static func face(isBack: Bool) -> Shape {
        let columns = 14, side: Float = isBack ? -1 : 1
        var vertices: [SIMD4<Float>] = [], indices: [UInt16] = []
        for row in 0 ... 1 { for i in 0 ... columns {
            let u = Float(i) / Float(columns), v = Float(row)
            vertices.append([(u - 0.5) * Size.cardW * side, (v - 0.5) * Size.cardH, Size.cardT / 2 * side, 1])
            vertices.append([u, v, 0, 0])
        } }
        for i in 0 ..< columns {
            let a = UInt16(i), b = a + 1, c = a + UInt16(columns) + 1, d = c + 1
            indices += [a, b, d, a, d, c]
        }
        return (vertices, indices)
    }

    static func edge() -> Shape {
        let r = Size.cardRadius - 0.012, cx = Size.cardW / 2 - Size.cardRadius, cy = Size.cardH / 2 - Size.cardRadius
        var outline: [SIMD2<Float>] = []
        for (x, y, quarter) in [(cx, cy, 0), (-cx, cy, 1), (-cx, -cy, 2), (cx, -cy, 3)] as [(Float, Float, Int)] {
            for i in 0 ... 5 {
                let a = (Float(quarter) + Float(i) / 5) * .pi / 2
                outline.append([x + cos(a) * r, y + sin(a) * r])
            }
            // The long top and bottom edges need points of their own to follow a bend.
            if quarter % 2 == 0 { for i in 1 ..< 10 { outline.append([x - (x < 0 ? -1 : 1) * 2 * cx * Float(i) / 10, y + (y < 0 ? -1 : 1) * r]) } }
        }
        var vertices: [SIMD4<Float>] = [], indices: [UInt16] = []
        for (i, p) in outline.enumerated() {
            for z in [Size.cardT / 2, -Size.cardT / 2] { vertices += [[p.x, p.y, z, 1], .zero] }
            let a = UInt16(i * 2), b = UInt16((i + 1) % outline.count * 2)
            indices += [a, a + 1, b, b, a + 1, b + 1]
        }
        return (vertices, indices)
    }

    /// One vector per vertex: u, v, the side and whether it is on the strip. The shader makes the rest.
    static func sheet(side: Int, isStrip: Bool) -> Shape {
        let columns = 96, rows = isStrip ? 8 : 56
        var vertices: [SIMD4<Float>] = [], indices: [UInt16] = []
        for j in 0 ... rows { for i in 0 ... columns {
            vertices.append([Float(i) / Float(columns), Float(j) / Float(rows), Float(side), isStrip ? 1 : 0])
            guard i < columns, j < rows else { continue }
            let a = UInt16(j * (columns + 1) + i), b = a + 1, c = a + UInt16(columns) + 1, d = c + 1
            indices += side > 0 ? [a, b, d, a, d, c] : [a, d, b, a, c, d]
        } }
        return (vertices, indices)
    }
}
