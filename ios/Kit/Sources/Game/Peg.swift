import Drawing
import simd

/// A peg with its price tag (web/src/store/rack.ts).
package final class Peg {
    private let set: String
    private var label: TagLabel, next: TagLabel?
    /// How far the tag has turned over to its next label, from 0 to 1.
    private var turned: Float = 1
    private var shadow: SIMD2<Float>, dark: Float = 1, swing: Float = 0, shown: Float = 1
    private var isBare = false

    package init(_ set: String, _ label: TagLabel) {
        self.set = set
        self.label = label
        // A hanger is smaller than a pack, and so is its shadow.
        shadow = label == .coming ? [0.8, 0.62] : [1, 1]
    }

    /// The tag turns over and says something else, unless it says this already.
    func relabel(_ label: TagLabel) {
        guard label != next ?? self.label else { return }
        next = label
        turned = 0
    }

    /// The tag swings along with the pack, a little. It makes way for the words while its pack isNear. The shadow is gone while
    /// the peg isBare.
    package func step(_ dt: Float, swing: Float, isNear: Bool, isBare: Bool) {
        self.swing = swing
        self.isBare = isBare
        shown += ((isNear ? 0 : 1) - shown) * ease(9, dt)
        dark += ((isBare ? 0 : 1) - dark) * ease(isBare ? 9 : 5, dt)
        // After a hanger come packs, never the other way round.
        if isBare { shadow = [1, 1] }
        guard turned < 1 else { return }
        turned = min(1, turned + dt / 0.5)
        // It is edge-on halfway, where the new label takes the old one's place.
        if turn >= 0.5, let next {
            label = next
            self.next = nil
        }
    }

    private var turn: Float { smooth(0, 1, turned) }
    var isResting: Bool { turned == 1 && min(shown, 1 - shown) < 0.004 && min(dark, 1 - dark) < 0.004 }

    package func picture(_ model: float4x4) -> Picture.Store.Peg {
        let flip = turned < 1 ? (turn < 0.5 ? turn : turn - 1) * .pi : 0
        let tag = Pose(position: [0, 0.95 + Size.tagH / 2 - 0.35, Size.tip], rotation: [flip, 0, swing * 0.35])
        return .init(model: model, shadow: shadow, dark: dark, tag: model * tag.matrix, label: .tag(set: set, label), shown: shown)
    }
}
