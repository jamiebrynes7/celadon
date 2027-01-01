import Drawing
import Foundation
@testable import Game
import Testing

/// As web/src/collection/turning.test.ts.
struct TurningTests {
    private func run(_ turning: inout Turning, _ seconds: Float, _ place: SourceLocation = #_sourceLocation) {
        for _ in 0 ..< Int((seconds * 60).rounded()) {
            turning.step(1 / 60)
            #expect(turning.leaves.allSatisfy { (0 ... .pi).contains($0.curve.root) && (0 ... .pi).contains($0.tip.x) }, "a page goes through the others", sourceLocation: place)
        }
    }

    /// Drags over some frames, to this far, and lets go.
    private func swipe(_ turning: inout Turning, to: Float, frames: Int, isCancelled: Bool = false) -> Bool {
        turning.grab(-1)
        for i in 1 ... frames {
            turning.drag(to * Float(i) / Float(frames))
            turning.step(1 / 60)
        }
        return turning.release(isCancelled: isCancelled)
    }

    /// Lets go, which turns nothing.
    private func release(_ turning: inout Turning, _ isCancelled: Bool = false, _ place: SourceLocation = #_sourceLocation) {
        let isTurned = turning.release(isCancelled: isCancelled)
        #expect(!isTurned, sourceLocation: place)
    }

    @Test func aShortFlickTurnsAPageAndASlowNudgeLetsItFallBack() {
        var turning = Turning(pages: 12, turned: 0)
        #expect(swipe(&turning, to: -0.4, frames: 7) && turning.turned == 1)
        run(&turning, 2)
        #expect(abs(turning.leaves[0].tip.x - .pi) < 0.01)
        #expect(!swipe(&turning, to: -0.24, frames: 60) && turning.turned == 1)
        #expect(swipe(&turning, to: 0.4, frames: 7))
        run(&turning, 2)
        #expect(turning.turned == 0 && !turning.leaves[0].isMoving)
    }

    @Test func aDragThatComesBackOrThatTheSystemEndsTurnsNothing() {
        var turning = Turning(pages: 12, turned: 3)
        turning.grab(-1)
        for across in [-0.6, -1.2, -0.6, -0.1, -0.1, -0.1] as [Float] {
            turning.drag(across)
            run(&turning, 0.1)
        }
        release(&turning)
        #expect(!swipe(&turning, to: -1.2, frames: 10, isCancelled: true))
        #expect(turning.turned == 3)
    }

    @Test func theLastPageOnlyLiftsAndBeforeTheFirstThereIsNothingToTurn() {
        var turning = Turning(pages: 12, turned: 11)
        turning.grab(-1)
        turning.drag(-1.8)
        run(&turning, 1)
        #expect((0.2 ... 0.31).contains(turning.leaves[11].tip.x), "it gives a little")
        release(&turning)
        run(&turning, 2)
        #expect(turning.turned == 11 && !turning.leaves[11].isMoving)
        turning.go(to: 0)
        run(&turning, 3)
        #expect(!swipe(&turning, to: 1.8, frames: 10))
        let isTurned = turning.go(to: -1)
        #expect(!isTurned && turning.turned == 0)
    }

    @Test func pagesInARowTurnTogetherAndWhatIsBelowThemIsInView() {
        var turning = Turning(pages: 7, turned: 1)
        #expect(turning.inView == 0 ... 1)
        turning.go(to: 2)
        run(&turning, 0.1)
        turning.go(to: 3)
        run(&turning, 0.1)
        #expect(turning.leaves[1].isMoving && turning.leaves[2].isMoving)
        #expect(turning.inView == 0 ... 3)
        run(&turning, 3)
        #expect(turning.inView == 2 ... 3)
    }

    @Test func turnedPagesOpenWithTheCover() {
        var turning = Turning(pages: 7, turned: 2)
        for angle in [1, .pi] as [Float] {
            turning.carry(angle)
            #expect(turning.leaves.map(\.tip.x) == [angle, angle, 0, 0, 0, 0, 0])
        }
        // Once it's open, turning a page takes it off the cover.
        turning.go(to: 1)
        run(&turning, 0.1)
        turning.carry(.pi)
        #expect(turning.leaves[1].tip.x < .pi)
    }

    @Test(arguments: [-1, 1] as [Float]) func aPageThatIsHeldBendsAndItsEdgeStaysWithTheFinger(direction: Float) {
        var turning = Turning(pages: 12, turned: 5)
        let i = direction < 0 ? 5 : 4
        turning.grab(-1)
        for across in [0.4, 0.9, 1.5] as [Float] {
            turning.drag(direction * across)
            run(&turning, 1)
            let curve = turning.leaves[i].curve
            #expect(abs(curve.edge - -direction * (1 - across)) < 0.02)
            #expect(turning.inView.lowerBound <= 4 && turning.inView.upperBound >= (direction < 0 ? 6 : 5), "nothing is below it")
            #expect((curve.tip - curve.root) * -direction > 0.4, "it is stiff")
            // The same curve is what is drawn.
            #expect(abs(curve.place(BinderSize.pageW, 0).x - (BinderSize.gutter * cos(curve.root) + curve.edge * BinderSize.pageW)) < 1e-3)
        }
    }

    @Test(arguments: [false, true]) func aBinderThatClosesTakesThePageOutOfTheHand(isCancelled: Bool) {
        var turning = Turning(pages: 7, turned: 2)
        turning.grab(0)
        turning.drag(-1.5)
        run(&turning, 0.3)
        turning.settle()
        turning.drag(-1.6)
        turning.carry(0.5)
        release(&turning, isCancelled)
        turning.carry(0.4)
        run(&turning, 0.1)
        #expect(turning.leaves.map(\.tip.x) == [0.4, 0.4, 0, 0, 0, 0, 0])
        #expect(turning.turned == 2)
    }

    @Test func aBinderOfOnePageStaysAtIt() {
        var turning = Turning(pages: 1, turned: 4)
        #expect(turning.turned == 0 && turning.inView == 0 ... 0 && !turning.hasBack && !turning.hasMore)
        #expect(!swipe(&turning, to: -1, frames: 10))
    }
}
