import Drawing
import simd

// r[impl store.front.next]
/// The packs behind the one in front, of which there are always as many (web/src/store/stock.ts). They are plain dark sheets,
/// because nobody knows their wrappers yet.
package final class Stock {
    /// How far apart they are.
    package static let step: Float = 1.15
    /// From where a sheet hangs to its middle.
    static let middle = Pose(position: [0, -Size.packH / 2 + 0.3, 0]).matrix

    /// How far each is askew.
    private let lean: [Float]
    /// How far the packs still have to move up after the front one was taken, in places.
    private var behind: Float = 0
    /// Seconds until new stock comes.
    private var wait: Float
    private var swing: Float = 0

    /// New stock comes through the wall after these seconds. Without them, the packs hang there already.
    init(after wait: Float? = nil, luck: inout Luck) {
        self.wait = wait ?? 0
        if wait != nil { behind = 4 }
        lean = [1, -1, 1].map { $0 * luck.between(0.034, 0.064) }
    }

    /// For a still, that looks the same each time.
    package init(lean: [Float]) {
        self.lean = lean
        wait = 0
    }

    /// The next pack came forward, so the others move up.
    func moveUp() { behind = 1 }

    var isThere: Bool { wait <= 0 }
    var isResting: Bool { isThere && behind < 0.002 }

    package func step(_ dt: Float, swing: Float) {
        wait -= dt
        if isThere { behind *= 1 - ease(4.5, dt) }
        self.swing = swing
    }

    /// What darkens a pack in front that is still coming out of the shade.
    package static func shade(over pack: Picture.Pack, _ shade: Float) -> Picture.Store.Sheet { .init(model: pack.model * Pose(position: [0, 0, 0.75]).matrix, shade: shade) }

    /// peg is where a pack hangs.
    package func picture(on peg: float4x4) -> [Picture.Store.Sheet] {
        lean.enumerated().map { i, lean in
            let i = Float(i)
            // They hang from the same peg, each a little askew, and swing less the further back they are.
            let pose = Pose(position: [lean * 3, 0, -Stock.step * (i + 1 + behind)], rotation: [0, 0, lean + swing * (0.75 - i * 0.2)])
            return .init(model: peg * pose.matrix * Stock.middle)
        }
    }
}
