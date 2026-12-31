import Drawing
import Foundation
@testable import Game
import Testing

/// As web/src/gestures.test.ts.
struct PressTests {
    /// Moves a finger by (dx, dy) in ms milliseconds, at an even speed, then holds it still for hold, which sends no moves.
    private func swipe(_ dx: Float, _ dy: Float, _ ms: Double, hold: Double = 0) -> Press.Outcome {
        var press = Press(Touch(x: 200, y: 400, t: 1))
        let steps = max(1, Int((ms / 16).rounded()))
        for i in 1 ... steps {
            let share = Float(i) / Float(steps)
            press.move(Touch(x: 200 + dx * share, y: 400 + dy * share, t: 1 + ms * Double(share) / 1000))
        }
        return press.lift(Touch(x: 200 + dx, y: 400 + dy, t: 1 + (ms + hold) / 1000))
    }

    @Test func aShortPressThatStaysPutIsATap() {
        #expect(swipe(0, 0, 80) == .tap)
        #expect(swipe(6, 5, 200) == .tap)
    }

    @Test func aLongPressIsNoTap() { #expect(swipe(0, 0, 100, hold: 400) == .drag) }

    @Test func aFingerThatWandersAndComesBackIsNoTap() {
        var press = Press(Touch(x: 0, y: 0, t: 0))
        press.move(Touch(x: 30, y: 0, t: 0.06))
        press.move(Touch(x: 0, y: 0, t: 0.12))
        #expect(press.lift(Touch(x: 0, y: 0, t: 0.13)) == .drag)
    }

    @Test func aFingerThatLiftsFarAwayWithoutAMoveIsNoTap() {
        var press = Press(Touch(x: 0, y: 0, t: 0))
        #expect(press.lift(Touch(x: 0, y: 90, t: 0.1)) == .drag)
    }

    @Test(arguments: [1, -1] as [Float]) func aShortFastSwipeIsAFlickInItsDirection(_ way: Float) throws {
        guard case let .flick(direction, vx, _) = swipe(120 * way, 10, 120) else { throw NoFlick() }
        #expect(direction == way)
        #expect(vx.rounded() == 1000 * way)
    }
    private struct NoFlick: Error {}

    @Test(arguments: [0.1, 0.108]) func aFlickStillCountsWhenASlowFrameLeavesItASingleMove(up: Double) {
        var press = Press(Touch(x: 0, y: 0, t: 0))
        press.move(Touch(x: 200, y: 0, t: 0.1))
        if case .flick = press.lift(Touch(x: 200, y: 0, t: up)) {} else { Issue.record("no flick") }
    }

    @Test func aSlowDragIsNoFlickHoweverFarItGoes() {
        #expect(swipe(120, 0, 400) == .drag)
        #expect(swipe(300, 0, 900) == .drag)
    }

    @Test func aSwipeThatStopsBeforeTheFingerLiftsIsNoFlick() {
        #expect(swipe(120, 0, 60, hold: 100) == .drag)
        #expect(swipe(120, 0, 60, hold: 180) == .drag)
    }

    @Test func aSwipeUpOrDownIsNoFlick() {
        #expect(swipe(20, 150, 120) == .drag)
        #expect(swipe(80, -80, 120) == .drag)
    }
}

struct SpringTests {
    @Test func itComesToRestWhereItShould() {
        var spring = Spring(freq: 11, damp: 0.72)
        spring.to = 1
        for _ in 0 ..< 180 { spring.step(1 / 60) }
        #expect(abs(spring.x - 1) < 0.001 && abs(spring.v) < 0.01)
    }

    @Test func aDroppedFrameDoesNotUpsetIt() {
        var smooth = Spring(freq: 38, damp: 0.18), late = smooth
        smooth.to = 1
        late.to = 1
        for _ in 0 ..< 12 { smooth.step(1 / 120) }
        late.step(0.1)
        #expect(abs(smooth.x - late.x) < 0.1)
        for _ in 0 ..< 100 { late.step(0.05) }
        #expect(abs(late.x - 1) < 0.01)
    }

    @Test func easingTakesTheSameTimeAtAnyRate() {
        var x: [Float] = [0, 0]
        for _ in 0 ..< 30 { x[0] += (1 - x[0]) * ease(6, 1 / 30) }
        for _ in 0 ..< 120 { x[1] += (1 - x[1]) * ease(6, 1 / 120) }
        #expect(abs(x[0] - x[1]) < 0.0001)
    }

    @Test func aSeedAlwaysGivesTheSameLuck() {
        var one = Luck(state: 7), same = Luck(state: 7), other = Luck(state: 8)
        let numbers = (0 ..< 5).map { _ in one.unit() }
        #expect(numbers == (0 ..< 5).map { _ in same.unit() })
        #expect(numbers != (0 ..< 5).map { _ in other.unit() })
        #expect(numbers.allSatisfy { (0 ..< 1).contains($0) })
    }
}

/// As web/src/motion.test.ts, and what was tuned there.
struct TiltTests {
    /// A phone whose top is lifted by some degrees from lying flat, and which leans to the right by others.
    private struct Phone {
        var tilt = Tilt(), time = 1.0
        mutating func hold(_ up: Double, _ right: Double = 0, frames: Int = 1) {
            let p = up * .pi / 180, r = right * .pi / 180
            for _ in 0 ..< frames {
                time += 0.016
                tilt.follow(gravity: [Float(sin(r)), Float(-sin(p) * cos(r)), Float(-cos(p) * cos(r))], at: time)
                tilt.step(0.016)
            }
        }
    }

    @Test func itFollowsThePhoneBothWays() {
        var phone = Phone()
        phone.hold(40)
        #expect(phone.tilt.x == 0 && phone.tilt.y == 0)
        for i in 1 ... 10 { phone.hold(40 + Double(i) * 2) }
        #expect(phone.tilt.x > 0.05)
        #expect(abs(phone.tilt.y) < 0.001)
        phone = Phone()
        phone.hold(40)
        for i in 1 ... 10 { phone.hold(40, Double(i) * 2) }
        #expect(phone.tilt.y > 0.05)
    }

    @Test func aPhoneHeldStillMeansStraightOn() {
        var phone = Phone()
        phone.hold(40)
        phone.hold(65, 10, frames: 20)
        #expect(phone.tilt.x > 0.1)
        phone.hold(65, 10, frames: 300)
        #expect(abs(phone.tilt.x) < 0.01 && abs(phone.tilt.y) < 0.01)
    }

    @Test func itNeverGoesPastItsLimitAndTurningBackCountsAtOnce() {
        var phone = Phone()
        phone.hold(0)
        for i in 1 ... 80 { phone.hold(Double(i)) }
        let furthest = phone.tilt.x
        #expect(furthest > 0.4 && furthest <= 0.55)
        for i in 1 ... 5 { phone.hold(80 - Double(i) * 2) }
        #expect(phone.tilt.x < furthest)
    }

    @Test func onceStoppedItReturnsToStraightOnAndStaysThere() {
        var phone = Phone()
        phone.hold(40)
        for up in stride(from: 40.0, to: 60, by: 2) { phone.hold(up) }
        #expect(abs(phone.tilt.x) > 0.05)
        phone.tilt.stop()
        let before = abs(phone.tilt.x)
        phone.tilt.step(0.016)
        #expect(abs(phone.tilt.x) < before, "at once")
        for _ in 0 ..< 60 { phone.tilt.step(0.016) }
        #expect(abs(phone.tilt.x) < 0.001)
    }
}
