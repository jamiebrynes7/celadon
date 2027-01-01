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

    // MARK: The pegs of the store, in the size of a pack that hangs on one (web/src/store/rack.ts)

    private static let bends: Float = 0.12, pieces = 28, sides = 10

    /// What a pack hangs on, and the holder of its price tag above it.
    static func peg() -> Shape { wire([[0, 0, Size.wall], [0, 0, 0], [0, 0, Size.tip - 0.45], [0, 0.18, Size.tip - 0.08], [0, 0.6, Size.tip]], thick: 0.13) }
    static func holder() -> Shape { wire([[0, 0.95, Size.wall], [0, 0.95, 0], [0, 0.95, Size.tip - 0.15]], thick: 0.085) }

    /// A wire through these points, which are all in the plane x = 0. It bends like Three.js's CatmullRomCurve3. Two vectors per
    /// vertex: its position, and its normal.
    private static func wire(_ points: [SIMD3<Float>], thick: Float) -> Shape {
        func at(_ t: Float) -> SIMD3<Float> {
            let along = t * Float(points.count - 1), i = min(Int(along), points.count - 2), f = along - Float(i), a = points[i], b = points[i + 1]
            let before = i > 0 ? points[i - 1] : 2 * a - b, after = i + 2 < points.count ? points[i + 2] : 2 * b - a
            let from = bends * (b - before), to = bends * (after - a)
            let square = f * f, cube = square * f
            return a + from * f + (3 * (b - a) - 2 * from - to) * square + (2 * (a - b) + from + to) * cube
        }
        // The pieces are of one length, however the points lie.
        let fine = (0 ... 400).map { at(Float($0) / 400) }
        var lengths: [Float] = [0]
        for i in 1 ..< fine.count { lengths.append(lengths[i - 1] + distance(fine[i - 1], fine[i])) }
        let line = (0 ... pieces).map { piece in
            let wanted = lengths.last! * Float(piece) / Float(pieces), i = max(1, lengths.firstIndex { $0 >= wanted } ?? fine.count - 1)
            return mix(fine[i - 1], fine[i], (wanted - lengths[i - 1]) / (lengths[i] - lengths[i - 1]))
        }
        var vertices: [SIMD4<Float>] = [], indices: [UInt16] = []
        for (j, p) in line.enumerated() {
            let way = normalize(line[min(pieces, j + 1)] - line[max(0, j - 1)]), x = SIMD3<Float>(1, 0, 0), y = cross(way, x)
            for i in 0 ... sides {
                let a = Float(i) / Float(sides) * 2 * .pi, normal = cos(a) * x + sin(a) * y
                vertices += [SIMD4(p + thick * normal, 0), SIMD4(normal, 0)]
                guard i < sides, j < pieces else { continue }
                let k = UInt16(j * (sides + 1) + i), next = k + UInt16(sides) + 1
                indices += [k, k + 1, next + 1, k, next + 1, next]
            }
        }
        return (vertices, indices)
    }

    // MARK: The parts of a binder (web/src/collection/binder.ts). Two vectors per vertex: its position with u, and its normal with v

    /// Three.js's BoxGeometry with a size of 1: six faces of so many squares along either side.
    private static func boxFaces(_ n: Int) -> [(at: SIMD3<Float>, normal: SIMD3<Float>)] {
        let faces: [(x: SIMD3<Float>, y: SIMD3<Float>, z: SIMD3<Float>)] = [
            ([0, 0, -1], [0, 1, 0], [1, 0, 0]), ([0, 0, 1], [0, 1, 0], [-1, 0, 0]), ([1, 0, 0], [0, 0, -1], [0, 1, 0]),
            ([1, 0, 0], [0, 0, 1], [0, -1, 0]), ([1, 0, 0], [0, 1, 0], [0, 0, 1]), ([-1, 0, 0], [0, 1, 0], [0, 0, -1]),
        ]
        return faces.flatMap { face in
            (0 ... n).flatMap { j in (0 ... n).map { i in
                let along = (Float(i) / Float(n) - 0.5) * face.x, up = (Float(j) / Float(n) - 0.5) * face.y
                return (along + up + face.z / 2, face.z)
            } }
        }
    }

    /// The triangles of grids of n by n squares.
    private static func grids(_ count: Int, _ n: Int) -> [UInt16] {
        (0 ..< count).flatMap { grid in (0 ..< n * n).flatMap { k -> [UInt16] in
            let a = UInt16(grid * (n + 1) * (n + 1) + k / n * (n + 1) + k % n), b = a + 1, c = a + UInt16(n) + 1, d = c + 1
            return [a, b, d, a, d, c]
        } }
    }

    static func box() -> Shape { (boxFaces(1).flatMap { [SIMD4($0.at, 0), SIMD4($0.normal, 0)] }, grids(6, 1)) }

    /// Three.js's RoundedBoxGeometry, with two pieces to a corner, standing on its left side.
    static func roundedBox(_ size: SIMD3<Float>, radius r: Float) -> Shape {
        let n = 5, inner = size / 2 - r, arc = Float.pi * r / 2
        func sign(_ x: Float) -> Float { x > 0 ? 1 : x < 0 ? -1 : 0 }
        /// How far along a side something is that faces this way, where a corner takes as much as it is long.
        func along(_ at: SIMD3<Float>, _ normal: SIMD3<Float>, _ face: SIMD3<Float>, axis: Int, other: Int) -> Float {
            var flat = normal
            flat[other] = 0
            flat = normalize(flat)
            let whole = arc + max(size[axis] - 2 * r, 0), corner = 0.5 * arc / whole, turned = 1 - acos(clamp(dot(flat, face), -1, 1)) / (.pi / 4)
            return at[axis] > 0 ? turned * corner : 1 - turned * corner
        }
        var vertices: [SIMD4<Float>] = []
        for (at, face) in boxFaces(n) {
            let signs = SIMD3(sign(at.x), sign(at.y), sign(at.z)), normal = normalize(at - signs * 0.5 / Float(n))
            let (u, v): (Int, Int) = face.x != 0 ? (2, 1) : face.y != 0 ? (0, 2) : (0, 1)
            func part(_ axis: Int, _ other: Int) -> Float { along(at, normal, face, axis: axis, other: other) }
            let isMirrored = face.x < 0 || face.y != 0 || face.z > 0, isUp = face.y > 0
            let p = inner * signs + normal * r + [size.x / 2, 0, 0]
            vertices += [SIMD4(p, isMirrored ? 1 - part(u, v) : part(u, v)), SIMD4(normal, isUp ? part(v, u) : 1 - part(v, u))]
        }
        return (vertices, grids(6, n))
    }

    /// A ring around the z axis, or half of one that arches towards the viewer.
    static func ring(_ radius: Float, _ tube: Float, pieces: Int, isHalf: Bool) -> Shape {
        let sides = 10
        var vertices: [SIMD4<Float>] = [], indices: [UInt16] = []
        for j in 0 ... sides { for i in 0 ... pieces {
            let a = Float(j) / Float(sides) * 2 * .pi, b = Float(i) / Float(pieces) * (isHalf ? .pi : 2 * .pi), out = SIMD3(cos(b), sin(b), 0)
            let normal = out * cos(a) + [0, 0, sin(a)], p = out * radius + normal * tube
            func laid(_ p: SIMD3<Float>) -> SIMD4<Float> { isHalf ? [p.x, -p.z, p.y, 0] : SIMD4(p, 0) }
            vertices += [laid(p), laid(normal)]
            guard j < sides, i < pieces else { continue }
            let k = UInt16(j * (pieces + 1) + i), next = k + UInt16(pieces) + 1
            indices += [next, k, next + 1, k, k + 1, next + 1]
        } }
        return (vertices, indices)
    }

    static func disc(_ radius: Float) -> Shape {
        let pieces = 32
        let edge = (0 ..< pieces).map { i in SIMD4(cos(Float(i) / Float(pieces) * 2 * .pi) * radius, sin(Float(i) / Float(pieces) * 2 * .pi) * radius, 0, 0) }
        return ([.zero, [0, 0, 1, 0]] + edge.flatMap { [$0, [0, 0, 1, 0]] }, (0 ..< pieces).flatMap { [0, UInt16($0) + 1, UInt16(($0 + 1) % pieces) + 1] })
    }

    // MARK: The pages of a binder. They bend, so their vertices are made for every frame, as LeafVertex in Shaders.metal

    private static let leafColumns = 28, leafRows = 8
    static let leafSize = (leafColumns + 1) * (leafRows + 1) * 3
    static func leafIndices() -> [UInt16] {
        (0 ..< leafRows).flatMap { j in (0 ..< leafColumns).flatMap { i -> [UInt16] in
            let a = UInt16(j * (leafColumns + 1) + i), b = a + 1, c = a + UInt16(leafColumns) + 1, d = c + 1
            return [a, b, d, a, d, c]
        } }
    }

    /// Writes leafSize vectors.
    static func leaf(_ curve: PageCurve, lift: Float, into vertices: UnsafeMutablePointer<SIMD4<Float>>) {
        var next = vertices
        for j in 0 ... leafRows { for i in 0 ... leafColumns {
            let along = BinderSize.pageW * Float(i) / Float(leafColumns), y = BinderSize.pageH * (Float(j) / Float(leafRows) - 0.5)
            let a = curve.angle(along, y), at = curve.place(along, y), right = SIMD3(cos(a), 0, sin(a)), away = normalize(cross(right, curve.place(along, y + 0.1) - at))
            next[0] = SIMD4(at + lift * away, along)
            next[1] = SIMD4(away, y + BinderSize.pageH / 2)
            next[2] = SIMD4(right, 0)
            next += 3
        } }
    }
}
