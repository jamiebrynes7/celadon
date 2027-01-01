import Drawing
import Foundation
import simd

/// The table with the ball on it, and all that they do with the pack that the player holds, places or taps
/// (web/src/home/catcher.ts and table.ts).
package final class Catcher {
    /// How high above the table the player holds a pack.
    static let held: Float = 3
    /// How far the table is below what the player holds. Packs lie on it at about z = 0.
    package static let table: Float = -0.6
    /// Seconds that a pack takes to the ball when it was tapped.
    private static let flight: Float = 0.55
    private static let light = SIMD3<Float>(1, 0.98, 0.91), dark = SIMD3<Float>(0.024, 0.04, 0.038)

    private let world: World
    var layout: HomeLayout

    /// 0 to 1: how close the held pack is, and the same as it can be seen.
    var near: Float = 0
    private var charge: Float = 0
    private var going: Catch?
    private var open: Float = 0, wobble: Float = 0, button: Float = 0, swell: Float = 0
    /// How much the opening covers, and in which colour. It goes away slowly once the opening has begun.
    private var cover: Float = 0, colour = Catcher.light
    private var emitting: Float = 0
    /// The last pack that was near the ball. Its light goes out by itself.
    private weak var lit: ShelfPack?

    init(world: World, layout: HomeLayout) {
        self.world = world
        self.layout = layout
    }

    /// A pack is on its way to the ball, or in it.
    var isCatching: Bool { going != nil }
    var isOver: Bool { going?.isOver ?? false }
    var isLetOut: Bool { going?.isLetOut ?? false }
    /// Whether the ball takes a pack that is let go now.
    var takes: Bool { near > 0.4 }

    /// How close a point is to the ball: 0 is too far to let go of a pack there.
    func nearness(_ x: Float, _ y: Float) -> Float { clamp(1.75 - hypot(x - layout.ball.x, y - layout.ball.y) / layout.radius, 0, 1) }

    /// The ball takes the pack. One that is torn is only passed on to the opening.
    func take(_ shelf: ShelfPack) {
        // One that was dragged here may still be on its way after the finger, but it needn't fly.
        going = Catch(shelf.isTorn ? .carryOn : .catching, isCalm: world.isCalm, flight: takes ? 0 : Catcher.flight)
    }

    func answer() { going?.answer() }
    func refuse() { going?.refuse() }
    func skip() { going?.skip() }

    /// How much there is of the pack's shadow. Light casts none, and nor does what the opening has covered.
    var shade: Float {
        let now = going?.moment ?? .init()
        return 1 - max(now.glow, now.cover)
    }

    /// The pack is on its way back, or the opening has it. It looks like any other again.
    func letGo(_ shelf: ShelfPack?) {
        if let shelf {
            shelf.rattle = .zero
            shelf.squeeze = 0
            shelf.isLight = false
            shelf.isVisible = true
        }
        going = nil
        near = 0
    }

    /// How dark the room is.
    var gloom: Float { min(1, charge * 0.8 + (going?.moment.cover ?? 0)) }
    /// Whether nothing moves but what always does.
    var isResting: Bool { going == nil && [charge, open, abs(wobble), button, cover].allSatisfy { $0 < 0.004 } && lit?.leak == nil }

    /// Where the pack is that the ball takes.
    private func aim(_ shelf: ShelfPack, _ now: Catch.Moment, isFlying: Bool, _ dt: Float) {
        let ball = layout.ball, r = layout.radius, time = world.isCalm ? 0 : world.time
        if isFlying {
            shelf.to = Pose(position: [ball.x, ball.y, Catcher.held], rotation: [0, clamp((ball.x - shelf.pose.position.x) * 0.1, -0.4, 0.4), 0], scale: ball.s)
            shelf.rate += (9 - shelf.rate) * ease(12, dt)
            return
        }
        shelf.rate = 30
        let hop = min(now.open, 1) * (1 - now.drop), up = 1 - now.drop
        shelf.to = Pose(
            position: [ball.x, ball.y + 0.12 * r * hop, Catcher.held * up + hop * 0.9 + Catcher.table * now.drop + 0.11 * r * now.drop],
            rotation: [-0.16 * hop, sin(time * 2.4) * 0.08 * up, -0.035 * up],
            scale: ball.s * (1 + 0.1 * hop) * up + 0.03 * now.drop
        )
    }

    /// Moves everything on. shelf is the pack that the player holds or the ball takes.
    func step(_ dt: Float, _ shelf: ShelfPack?) {
        let beats = going?.step(dt) ?? [], now = going?.moment ?? .init(), isFlying = going?.isFlying ?? false
        if let shelf, going != nil {
            aim(shelf, now, isFlying: isFlying, dt)
            near = nearness(shelf.pose.position.x, shelf.pose.position.y)
        }
        charge += ((shelf == nil ? 0 : near) - charge) * ease(9, dt)
        // It moves by itself while a pack is caught, and otherwise only goes back.
        open = going == nil ? open * (1 - ease(13, dt)) : now.open
        wobble += (now.wobble - wobble) * ease(going == nil ? 20 : 45, dt)
        button += (max(now.button, 0.85 * trembling) - button) * ease(22, dt)
        swell = now.swell
        if going != nil {
            cover = now.cover
            colour = world.isCalm ? Catcher.dark : Catcher.light
        } else { cover = max(0, cover - dt / 0.35) }

        if let shelf { lightPack(shelf, now, dt) } else { dim(dt) }
        for beat in beats { play(beat) }
    }

    /// Only what trembles in the player's hand, before the ball has it.
    private var trembling: Float { going?.isFlying ?? true ? charge : 0 }

    /// The pack rattles and leaks light, and sparks are pulled into it.
    private func lightPack(_ shelf: ShelfPack, _ now: Catch.Moment, _ dt: Float) {
        let time = world.time, isCalm = world.isCalm
        if lit !== shelf { lit?.leak = nil }
        lit = shelf
        shelf.isVisible = !now.isInside
        let shakes = isCalm ? 0 : charge * charge * (1 - now.drop)
        shelf.rattle = SIMD3(sin(time * 83) * 0.06, cos(time * 71) * 0.06, sin(time * 67) * 0.017) * shakes
        shelf.isLight = now.glow > 0.99
        let leak = Picture.Leak(strength: charge * charge * 0.85 * (1 - now.drop), rise: now.swell * (isCalm ? 0.45 : 1), turned: now.glow, drawn: now.drop, time: isCalm ? 0 : time)
        shelf.leak = leak.strength + now.swell + now.glow > 0.01 ? leak : nil
        // The light gets long and thin as it is drawn in.
        shelf.squeeze = isCalm ? 0 : sin(.pi * sqrt(now.drop))

        world.pull = shelf.pose.position
        guard !isCalm else { return }
        if charge > 0.15, now.drop < 0.7 { emitting += dt * charge * (going == nil ? 110 : 200 + 300 * now.glow) }
        let ball = layout.ball, r = layout.radius
        while emitting > 1 {
            emitting -= 1
            world.emit(1, tint(), .init(size: 0.5, span: 1, drag: 1.6, fall: 0, isPulled: true)) { l in
                let a = l.unit() * .pi * 2, out = r * (0.5 + 0.7 * l.unit())
                return ([ball.x + cos(a) * out, ball.y + sin(a) * out, 1.2], [-sin(a) * 2.1, cos(a) * 2.1 + 1, 0.5])
            }
        }
    }

    /// Once the opening has the pack, its light goes out.
    private func dim(_ dt: Float) {
        guard let lit, var leak = lit.leak else { return }
        leak.strength *= 1 - ease(8, dt)
        leak.rise *= 1 - ease(6, dt)
        leak.turned = 0
        lit.leak = leak.strength + leak.rise < 0.01 ? nil : leak
    }

    /// The colour of a spark is one of the foil's: any hue, with a saturation of 0.9 and a lightness of 0.62.
    private func tint() -> SIMD3<Float> {
        let hue = world.luck.unit(), strength: Float = 0.9 * (1 - abs(2 * 0.62 - 1))
        let rgb = SIMD3<Float>(0, 4, 2).indices.map { i in clamp(abs((hue * 6 + [0, 4, 2][i]).truncatingRemainder(dividingBy: 6) - 3) - 1, 0, 1) }
        return (SIMD3(rgb[0], rgb[1], rgb[2]) - 0.5) * strength + 0.62
    }

    private func play(_ beat: Catch.Beat) {
        switch beat {
        case .shut: world.feel(.shut)
        case .wobble: world.feel(.wobble)
        case .burst: world.feel(.burst)
        case .open, .click: break
        }
        guard !world.isCalm else { return }
        let (x, y, r) = (layout.ball.x, layout.ball.y, layout.radius)
        switch beat {
        case .open, .wobble: break
        case .shut:
            world.shake.v += 7
            world.punch.v += 0.5
        case .click:
            for i in [-1, 0, 1] as [Float] {
                let a = .pi / 2 - i * 0.62
                world.emit(1, [1, 0.86, 0.4], .init(size: 2.6, span: 0.7, drag: 3, fall: 0)) { _ in
                    ([x + cos(a) * r * 0.75, y + sin(a) * r * 0.75, 1.5], [cos(a) * 5, sin(a) * 5, 0])
                }
            }
        case .burst:
            world.shake.v += 12
            world.punch.v += 1.2
            for _ in 0 ..< 170 {
                world.emit(1, tint(), .init(size: 0.9, span: 1.1, drag: 2.4, fall: 1)) { l in
                    let a = l.unit() * .pi * 2, v = 4 + l.unit() * 17
                    return ([x + cos(a) * r * 0.3, y + sin(a) * r * 0.4, 2], [cos(a) * v, sin(a) * v, l.unit() * 5])
                }
            }
        }
    }

    // MARK: What it looks like

    /// table is where the table is on the screen.
    func draw(on table: float4x4, into p: inout Picture) {
        let r = layout.radius, time = world.isCalm ? 0 : world.time, isOpen = min(1, open), hold = trembling, lean = world.lean
        let beat = world.isCalm ? 0.8 : 0.76 + 0.24 * sin(world.time * 7), inside = isOpen * 0.85 + 0.55 * swell
        let jitter = world.isCalm ? 0 : (hold * hold * 0.014 + swell * (1 - isOpen) * 0.012) * r
        let place = Pose(
            position: [layout.ball.x + sin(world.time * 88) * jitter, layout.ball.y + cos(world.time * 73) * jitter * 0.8, Catcher.table],
            rotation: SIMD3(lean * 0.2, 0), scale: r * (1 + 0.05 * swell * (1 - isOpen))
        )
        let ball = Picture.Ball(
            model: table * place.matrix, open: open, wobble: wobble,
            lit: max(inside, 0.8 * hold * beat), button: button * (going == nil ? 0.85 + 0.15 * beat : 1),
            fan: min(1, inside + 0.62 * hold * hold), burst: swell * max(0, open - 0.1), tilt: [lean.y + open * 0.2, -lean.x], time: time
        )
        p.ball = ball
        let view = world.view, middle = Viewport.middle, packs = layout.packs
        p.table = .init(
            model: table * Pose(position: [0, middle, Catcher.table]).matrix, size: [view.w * 2, view.h * 1.5],
            ball: [layout.ball.x, layout.ball.y - middle, r], packs: [packs.x, packs.y - middle, packs.w * 0.62, packs.h * 0.72],
            apart: open * Size.travel * r, shift: ball.body.position.x * r, lit: min(1, inside + 0.5 * hold * beat)
        )
    }

    /// It stays when the table moves away, because the opening comes out of it.
    func veil(order: Int) -> Picture.Veil? {
        guard charge > 0.004 || cover > 0.004 else { return nil }
        return .init(ball: [layout.ball.x, layout.ball.y, layout.radius], far: hypot(world.view.w, world.view.h) / 2, dark: charge, cover: cover, colour: colour, order: order)
    }
}
