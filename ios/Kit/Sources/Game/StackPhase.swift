import Drawing
import Foundation
import simd

/// The cards in the player's hand, face down, turned and put away one by one (web/src/opening/stack-phase.ts).
final class StackPhase {
    /// How bright a duplicate is once it is turned over. It can still be looked at, so more than in the summary.
    private static let duplicate: Float = 0.4
    /// How many seconds a new card wobbles. By then it can't be seen any more.
    private static let wobbles: Float = 1.4

    private(set) var title = "", mark: Page.Mark?, hint = ""
    private let world: World, hand: Hand
    /// Called with how many cards are turned over, each time another one is.
    private let onTurned: (Int) -> Void
    private let onDone: () -> Void
    /// There once the last card is on top.
    private var reveal: Reveal?
    /// The card that was marked last.
    private var greeted: Int?
    /// That card's, if it is new. t is how long it has lasted.
    private var wobble: (t: Float, side: Float, pace: Float)?
    private var glinted = SIMD2<Float>()

    init(world: World, hand: Hand, onTurned: @escaping (Int) -> Void, onDone: @escaping () -> Void) {
        self.world = world
        self.hand = hand
        self.onTurned = onTurned
        self.onDone = onDone
        announce()
    }

    /// In the stack a card stops short of edge-on: seen from behind, the stack would give the last card away.
    var turnsFreely: Bool { reveal?.isShown ?? false }

    /// The card on top.
    private var index: Int { hand.gone }
    private var topIsFaceDown: Bool { hand.cards[index].isFaceDown }

    var button: String {
        let count = hand.cards.count, name = hand.cards[index].info.name
        if index == hand.last { return topIsFaceDown ? "Last card, face down. Turn it over" : "\(name). See all cards" }
        return topIsFaceDown ? "Card \(index + 1) of \(count), face down. Turn it over" : "\(name). Next card"
    }

    func tap() {
        if topIsFaceDown || reveal != nil { advance(1) } else { hint = "Flick for the next card" }
    }

    /// Turns the card on top, or puts it away. The speed is in world units per second.
    func advance(_ direction: Float, _ vx: Float = 0, _ vy: Float = 0) {
        if let reveal {
            if topIsFaceDown {
                reveal.begin()
                hint = ""
            } else if reveal.isSettled { onDone() }
        } else if topIsFaceDown { turn(direction) } else { putAway(direction, vx, vy) }
    }

    private func turn(_ direction: Float) {
        hand.cards[index].flip.x = -direction * .pi
        hand.cards[index].flip.to = 0
        hand.cards[index].flip.freq = 11
        hand.cards[index].flip.damp = 0.72
        world.sweepLight(0.9)
        world.feel(.turn)
        onTurned(index + 1)
        announce()
    }

    private func putAway(_ direction: Float, _ vx: Float, _ vy: Float) {
        let i = index
        hand.gone += 1
        hand.cards[i].rate = clamp(5 + abs(vx) * 0.12, 6, 11)
        hand.cards[i].to = Pose(position: [direction * (world.view.w / 2 + 7), Hand.height + clamp(vy * 0.12, -4, 4), 3], rotation: [0, direction * 0.5, -direction * 0.35])
        hand.cards[i].bendTo = 1.4
        world.feel(.putAway)
        world.sweepLight(0.55)
        announce()
    }

    private func announce() {
        let info = hand.cards[index].info, isDown = topIsFaceDown
        // Neither the colour nor the name may give a face-down card away.
        world.tint = mix(isDown ? Colours.neutral : Colours.light(info.type), Colours.neutral, 0.45)
        title = isDown ? "" : info.name
        mark = nil
        if index == hand.last {
            reveal = Reveal(world: world, info: info)
            hint = "Last card. Tap to turn it over"
        } else if index == 0 {
            hint = isDown ? "Tap to turn it over" : "Flick for the next card, or drag to turn it"
        } else { hint = "\(index + 1) of \(hand.cards.count)" }
    }

    func step(_ dt: Float) {
        layOut()
        hand.step(dt)
        greet()
        stepWobble(dt)
        for i in hand.cards.indices {
            if mayTell(i), !hand.cards[i].info.isNew { hand.cards[i].dim += (StackPhase.duplicate - hand.cards[i].dim) * ease(6, dt) }
            if i < index, abs(hand.cards[i].pose.position.x) > world.view.w / 2 + 6 { hand.cards[i].isVisible = false }
        }
        if let reveal, reveal.step(dt, card: &hand.cards[index]) {
            onTurned(index + 1)
            title = hand.cards[index].info.name
            hint = "Drag or tilt to turn it. Tap when you are done"
        }
        feelLight()
    }

    private func layOut() {
        let r = SIMD3(world.lean, 0)
        for i in index ..< hand.cards.count {
            // A turning card needs half its width of room, or it cuts through the stack behind it.
            let lift = i == index ? abs(sin(hand.cards[i].flip.x)) * (Size.cardW / 2 + 0.2) : 0
            // The whole stack tilts as one block, which keeps the next card hidden.
            let p = SIMD3(0, 0, -Float(i - index) * Size.cardT * 1.25 + lift).turned(by: r)
            hand.cards[i].to = Pose(position: p + [0, Hand.height, 0], rotation: r)
            hand.cards[i].rate = 26
            hand.cards[i].isVisible = i < index + 5
        }
    }

    /// Whether something may show that a card is new or a duplicate. The last card's spin comes first, because that is the high point.
    private func mayTell(_ i: Int) -> Bool { hand.cards[i].showsFace && (i != hand.last || reveal?.isSettled ?? false) }

    /// Marks a card. A new one also wobbles, and gold flies off its edges, except for the last card, which has its own show.
    private func greet() {
        guard greeted != index, mayTell(index) else { return }
        greeted = index
        let info = hand.cards[index].info
        mark = info.mark
        guard info.isNew, index != hand.last, !world.isCalm else { return }
        // Every card a little differently.
        wobble = (0, world.luck.unit() < 0.5 ? -1 : 1, 0.85 + world.luck.unit() * 0.3)
        world.flash = 0.35
        world.sweepLight(1.5)
        let style = Sparks.Style(size: 0.7, span: 1.1, drag: 2.6, fall: 3.5)
        for side in [-1, 1] as [Float] {
            world.emit(14, Colours.gold, style) { l in
                ([side * Size.cardW / 2, Hand.height + (l.unit() - 0.5) * Size.cardH, -0.3], [side * (2 + l.unit() * 9), (l.unit() - 0.3) * 8, l.unit() * 4])
            }
            world.emit(8, Colours.gold, style) { l in
                ([(l.unit() - 0.5) * Size.cardW, Hand.height + side * Size.cardH / 2, -0.3], [(l.unit() - 0.5) * 8, side * (2 + l.unit() * 7), l.unit() * 4])
            }
        }
    }

    /// Runs after the card has moved, because the wobble is on top of that.
    private func stepWobble(_ dt: Float) {
        guard var w = wobble else { return }
        w.t += dt
        guard greeted == index, w.t <= StackPhase.wobbles else { return wobble = nil }
        wobble = w
        let swell = w.t / 0.1
        // Two rhythms that never line up, each dying out by itself, look like a card in a hand and not like a machine.
        hand.cards[index].shiver = [0, w.side * 0.11 * exp(-3.8 * w.t) * sin(21 * w.pace * w.t), w.side * 0.042 * exp(-4.6 * w.t) * sin(33 * w.pace * w.t)]
        hand.cards[index].swell = 1 + 0.05 * swell * exp(1 - swell)
    }

    /// A holo ticks softly each time the light has moved on over its foil.
    private func feelLight() {
        guard hand.cards[index].foil != nil, mayTell(index) else { return }
        let by = length(world.lean - glinted)
        guard by > 0.09 else { return }
        glinted = world.lean
        world.feel(.glint(clamp(by * 3, 0.25, 0.6)))
    }
}
