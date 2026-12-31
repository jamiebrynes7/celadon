import Drawing
import simd

/// The meshes, as in web/src/gl/card.ts, pack.ts and ball.ts.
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

    // MARK: The ball, in its own size: its radius is 1, and it lies on z = 0 (web/src/gl/ball.ts)

    /// How high its middle is above its rim's foot.
    static let hubHeight = tall + dome
    /// Half of the slit between the halves, the width of the gold rim, how high the halves stand, and how much the enamel bulges.
    private static let slit: Float = 0.03, rimWidth: Float = 0.072, tall: Float = 0.11, dome: Float = 0.27
    private static let hubRadius: Float = 0.295

    /// One line around a shape: inset from its outline, at a height. enamel is how far it is inside an enamelled field, and negative on gold.
    private struct Row { var inset: Float, z: Float, enamel: Float }
    /// A side of an outline, walked with the shape on the left. Both take an inset and how far along it is.
    private struct Edge { var columns: Int, at: (Float, Float) -> SIMD2<Float>, along: (Float, Float) -> SIMD2<Float> }

    private static func rows(_ n: Int, _ make: (Float) -> Row) -> [Row] { (0 ... n).map { make(Float($0) / Float(n)) } }

    /// A rounded rim of gold that starts at an inset.
    private static func bead(from: Float, wide: Float, z: Float, high: Float) -> [Row] {
        rows(8) { part in
            let turn = part * .pi, inset = from + wide / 2 * (1 - cos(turn))
            return Row(inset: inset, z: z + high * sin(turn), enamel: max(from - inset, inset - from - wide))
        }
    }

    /// Lays bands of rows over every side. Within a band the surface is smooth, and between two there is an edge. Two vectors
    /// per vertex: its position with the enamel, and its normal. bulge is how much the surface bulges.
    private static func surface(_ edges: [Edge], _ bands: [[Row]], bulge: Float) -> Shape {
        var vertices: [SIMD4<Float>] = [], indices: [UInt16] = []
        for edge in edges { for rows in bands {
            let start = vertices.count / 2
            for (j, row) in rows.enumerated() {
                let before = rows[max(0, j - 1)], after = rows[min(rows.count - 1, j + 1)], dInset = after.inset - before.inset, dz = after.z - before.z
                for i in 0 ... edge.columns {
                    let part = Float(i) / Float(edge.columns), p = edge.at(row.inset, part), t = edge.along(row.inset, part)
                    let g = -2 * bulge * p
                    vertices.append([p.x, p.y, row.z + bulge * (1 - dot(p, p)), row.enamel])
                    // Inwards is to the left of the way along.
                    let along = SIMD3(t.x, t.y, dot(g, t)), inwards = SIMD3(-t.y * dInset, t.x * dInset, dz + (g.y * t.x - g.x * t.y) * dInset)
                    vertices.append(SIMD4(normalize(cross(along, inwards)), 0))
                    guard i < edge.columns, j < rows.count - 1 else { continue }
                    let k = UInt16(start + j * (edge.columns + 1) + i), up = k + UInt16(edge.columns) + 1
                    indices += [k, k + 1, up + 1, k, up + 1, up]
                }
            }
        } }
        return (vertices, indices)
    }

    static func ballHalf() -> Shape {
        func angle(_ inset: Float) -> Float { asin((slit + inset) / (1 - inset)) }
        func turn(_ inset: Float, _ part: Float) -> Float { lerp(angle(inset), .pi - angle(inset), part) }
        // The rows of enamel close in on the point that is furthest from the outline.
        let deepest = (1 - slit) / 2 - 1e-4
        return surface([
            Edge(columns: 28, at: { [cos(angle($0)) * (1 - $0) * ($1 * 2 - 1), slit + $0] }, along: { _, _ in [1, 0] }),
            Edge(columns: 72, at: { [cos(turn($0, $1)) * (1 - $0), sin(turn($0, $1)) * (1 - $0)] }, along: { [-sin(turn($0, $1)), cos(turn($0, $1))] }),
        ], [
            rows(1) { Row(inset: 0, z: $0 * tall, enamel: -rimWidth) },
            bead(from: 0, wide: rimWidth, z: tall, high: 0.036),
            rows(12) { part in
                let inset = rimWidth + (deepest - rimWidth) * pow(part, 1.6)
                return Row(inset: inset, z: tall - 0.004 + 0.018 * (1 - exp(-(inset - rimWidth) * 40)), enamel: inset - rimWidth)
            },
        ], bulge: dome)
    }

    static func ballHub() -> Shape {
        let circle = Edge(columns: 64, at: { SIMD2(cos($1 * .pi * 2), sin($1 * .pi * 2)) * (hubRadius - $0) }, along: { [-sin($1 * .pi * 2), cos($1 * .pi * 2)] })
        func field(_ from: Float, _ to: Float, z: Float, high: Float) -> [Row] {
            rows(6) { part in
                Row(inset: from + (to - from) * part, z: z + high * sin(part * .pi / 2), enamel: min(part * (to - from), to == hubRadius ? 1 : (1 - part) * (to - from)))
            }
        }
        return surface([circle], [
            rows(1) { Row(inset: 0, z: -0.16 + $0 * 0.2, enamel: -rimWidth) },
            bead(from: 0, wide: 0.07, z: 0.04, high: 0.032),
            field(0.07, 0.137, z: 0.036, high: 0.004),
            bead(from: 0.137, wide: 0.03, z: 0.04, high: 0.022),
            field(0.167, hubRadius, z: 0.042, high: 0.03),
        ], bulge: 0)
    }
}
