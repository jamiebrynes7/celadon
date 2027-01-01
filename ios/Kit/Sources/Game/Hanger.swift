import Drawing
import simd

/// A cardboard sign on the peg of a set that is still to come (web/src/store/hanger.ts). Its back says what opens the set.
package final class Hanger {
    package var condition: ComingSet.Condition
    private let colour: HangerColour
    private var spin = Spring(freq: 5, damp: 0.42), swing: Float = 0

    /// i counts the sets from the second one, and gives it its colour.
    package init(_ i: Int, _ condition: ComingSet.Condition) {
        colour = Hanger.colour(i)
        self.condition = condition
    }

    private static func colour(_ i: Int) -> HangerColour { HangerColour.allCases[max(0, i) % HangerColour.allCases.count] }
    private static func back(_ c: ComingSet.Condition) -> Art { .hangerBack(before: c.before, c.progress) }
    /// Both of its sides.
    static func art(_ i: Int, _ condition: ComingSet.Condition) -> [Art] { [.hangerFront(colour(i)), back(condition)] }

    var showsBack: Bool { Int((spin.to / .pi).rounded()) % 2 != 0 }

    /// Turns it to its other side.
    package func turn(_ direction: Float) { spin.to += direction * .pi }

    func settle() { spin.settle() }

    package func step(_ dt: Float, swing: Float) {
        spin.step(dt)
        self.swing = swing
    }

    var isResting: Bool { spin.isResting }

    /// How it is turned, by the hole that it hangs by.
    var rotation: SIMD3<Float> { Hanger.rotation(turn: spin.x, swing: swing) }
    package static func rotation(turn: Float, swing: Float) -> SIMD3<Float> { [0, turn, swing * 1.5] }

    package func picture(_ model: float4x4) -> Picture.Store.Hanger { .init(model: model, front: .hangerFront(colour), back: Hanger.back(condition)) }
}
