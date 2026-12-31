import simd

/// What the page says while a pack is opened.
struct Words: Equatable {
    var title = "", mark = "", hint = "", isGold = false
}

/// The opening of one pack: tearing it, turning its cards over one by one, and the last card's show. It knows nothing of
/// the screen or the clock, so a scene can play it as well as a player (pack-phase.ts, stack-phase.ts and reveal.ts).
final class Opening {
    enum Part: String { case sealed, emerging, stack, reveal }

    private(set) var part = Part.sealed
    var world: World
    var words = Words()
    var feel: (Feel) -> Void = { _ in }

    private var cards: [Card]
    /// How many cards, from the first, have left the stack.
    private(set) var gone = 0
    private var last: Int { cards.count - 1 }

    init(art: Art, seed: UInt64) {
        world = World(seed: seed)
        cards = art.cards.map(Card.init)
        world.tint = mix(display(UInt32(art.info.tint.dropFirst(), radix: 16) ?? 0x2F6A5C), Colours.neutral, 0.25)
        for i in cards.indices { cards[i].flip.set(.pi) }
        words.hint = "Drag across the top to tear it open"
    }

    // MARK: The player's finger

    /// The top of a sealed pack is for tearing, and the rest of it for turning it round.
    private enum Hold { case tear, turn, tilt }
    private var hold: Hold?, press: Press?

    func down(_ p: Press.Point) {
        guard press == nil else { return }
        press = Press(p)
        // The band is far taller than the crimp: a thumb can't hit a one-centimetre strip.
        hold = part != .sealed ? .tilt : world.view.at(p.x, p.y).y - packAt.y > Size.packH * 0.22 ? .tear : .turn
    }

    func move(_ p: Press.Point) {
        guard press != nil, let hold else { return }
        press!.move(p)
        let dx = press!.dx, dy = press!.dy
        switch hold {
        case .tear:
            guard part == .sealed else { return }
            if tearTo == 0 {
                if abs(dx) < 7 { return }
                direction = dx < 0 ? -1 : 1
            }
            tearTo = max(tearTo, clamp((direction * world.view.at(p.x, p.y).x + Size.packW / 2) / Size.packW, 0.02, 1))
            yaw.to = direction * 0.10 + dx * 0.0004
            pitch.to = clamp(dy * 0.0012, -0.15, 0.2)
            if tearTo > 0.9 { finishTear() }
        case .turn:
            guard part == .sealed else { return }
            yaw.to = dx * 0.011
            pitch.to = clamp(dy * 0.006, -0.8, 0.8)
        case .tilt:
            world.tiltY.to = turnsFreely ? dx * 0.0105 : 1.15 * tanh(dx * 0.0068)
            world.tiltX.to = 0.95 * tanh(dy * 0.0062)
        }
    }

    func up(_ p: Press.Point, isCancelled: Bool = false) {
        guard var press else { return }
        let outcome = press.lift(p), held = hold
        self.press = nil
        hold = nil
        world.release()
        yaw.to = (yaw.x / (.pi * 2)).rounded() * .pi * 2
        pitch.to = 0
        guard !isCancelled, held == .tilt else { return }
        switch outcome {
        case .tap: tap()
        case let .flick(direction, vx, vy): advance(direction, vx / world.view.points, -vy / world.view.points)
        case .drag: break
        }
    }

    // MARK: The pack

    private var tear: Float = 0, tearTo: Float = 0, direction: Float = 1, hint: Float = 1
    /// How far the foil has torn since it last threw something off, and when the hand last felt it.
    private var torn: (since: Float, time: Float, felt: Float) = (0, 0, 0)
    private var t: Float = 0
    /// The pack swings in from above.
    private var packAt = SIMD3<Float>(0, 16, 0)
    private var yaw = { var s = Spring(freq: 8, damp: 0.75); s.x = 1.6; return s }()
    private var pitch = Spring(freq: 8, damp: 0.75), jolt = Spring(freq: 26, damp: 0.35)
    private var strip: (pose: Pose, v: SIMD3<Float>)? = (Pose(), .zero)
    private var mouth: Float = 0
    private var flecks: [Fleck] = []
    private var hasPack = true

    private struct Fleck { var p: SIMD3<Float>, v: SIMD3<Float>, r: Float, life: Float = 1 }

    private var packPose: Pose {
        Pose(position: packAt, rotation: [
            pitch.x - world.tilt.x * 0.8 + sin(world.time * 1.1) * 0.015,
            yaw.x + world.tilt.y * 0.9 + sin(world.time * 0.8) * 0.04,
            jolt.x * 0.12,
        ])
    }

    private var isLayered: Bool {
        switch part {
        // Before the pack is open its cards are only drawn if you could see into it.
        case .sealed: tear > 0.04 && cos(packPose.rotation.y) > 0.6
        case .emerging: t < 1.05
        default: false
        }
    }

    private func stepPack(_ dt: Float) {
        guard hasPack else { return }
        t += dt
        stepTear(dt)
        if part == .sealed { packAt += (SIMD3(0, 0.35, 0) - packAt) * ease(6, dt) }
        yaw.step(dt)
        pitch.step(dt)
        jolt.step(dt)
        let glow: Float = switch part {
        case .sealed: clamp(tear * 3, 0, 1) * 0.6
        case .emerging: 0.95 * (1 - smooth(0.55, 1, t))
        default: 0
        }
        mouth += (glow - mouth) * ease(12, dt)
        if part == .sealed {
            placeCards(rise: 0, settle: 0, snaps: true)
            return
        }
        if t > 0.12, var s = strip {
            s.v.y -= 38 * dt
            s.pose.position += s.v * dt
            s.pose.rotation += SIMD3(1.5, 0, -direction * 2.6) * dt
            strip = s.pose.position.y < -26 ? nil : s
        }
        let drop = max(0, t - 0.62)
        packAt.y = 0.35 - drop * drop * 46
        placeCards(rise: 3.4 * smooth(0.3, 0.75, t), settle: smooth(0.75, 1.2, t), snaps: t < 0.2)
        for i in cards.indices { cards[i].step(dt) }
        if t > 1.2 {
            hasPack = false
            takeCards()
        }
    }

    /// The foil follows the finger, and throws off flecks and sparks.
    private func stepTear(_ dt: Float) {
        let before = tear
        tear += (tearTo - tear) * ease(part == .emerging ? 16 : 24, dt)
        hint += ((tearTo > 0 || part != .sealed ? 0 : 1) - hint) * ease(8, dt)
        torn.since += tear - before
        torn.time += dt
        // The prototype did this at every frame, of which there were 60 a second.
        guard torn.time > 1 / 60 - 0.001 else { return }
        let moved = torn.since
        torn.since = 0
        torn.time = 0
        guard moved > 0.0015 else { return }
        jolt.v += moved * 14 * (world.luck.unit() - 0.35)
        if tear - torn.felt > 0.07 {
            torn.felt = tear
            feel(.rip(clamp(0.35 + moved * 12, 0.35, 0.9)))
        }
        let x = direction * (min(1, tear) - 0.5) * Size.packW, y = Size.packH * 0.42 + packAt.y
        if world.luck.unit() < moved * 40 {
            for _ in 0 ..< 2 {
                if flecks.count == 48 { flecks.removeFirst() }
                flecks.append(Fleck(p: [x, y, 0.3], v: [(world.luck.unit() - 0.5) * 7, 2 + world.luck.unit() * 5, 2 + world.luck.unit() * 5], r: world.luck.unit() * 6))
            }
        }
        world.emit(min(5, Int((moved * 60).rounded(.up))), Colours.gold, .init(size: 0.42, span: 0.6, drag: 2.5, fall: 12)) { l in
            ([x, y, 0.5], [(l.unit() - 0.5) * 9, 2 + l.unit() * 8, 1 + l.unit() * 6])
        }
    }

    private func stepFlecks(_ dt: Float) {
        for i in flecks.indices {
            flecks[i].life -= dt * 1.1
            flecks[i].v.y -= 20 * dt
            flecks[i].p += flecks[i].v * dt
            flecks[i].r += dt * 9
        }
        flecks.removeAll { $0.life <= 0 }
    }

    private func finishTear() {
        tearTo = 1.06
        part = .emerging
        t = 0
        strip = (Pose(), [direction * 9, 9, 6])
        words.hint = ""
        feel(.torn)
        jolt.v += 5
        world.punch.v += 1.1
        world.shake.v += 9
        world.flash = 0.42
        let y = packAt.y + Size.packH * 0.42
        world.emit(70, Colours.gold, .init(size: 0.75, span: 1.1, drag: 2.4, fall: 9)) { l in
            ([(l.unit() - 0.5) * Size.packW, y, 0.4], [(l.unit() - 0.5) * 16, 3 + l.unit() * 15, l.unit() * 7])
        }
    }

    /// Poses the cards inside the wrapper, risen this far out of it. At settle 1 they float free.
    private func placeCards(rise: Float, settle: Float, snaps: Bool) {
        let free = 1 - settle, r = packPose.rotation
        for i in cards.indices {
            let depth = lerp((Float(last) / 2 - Float(i)) * Size.cardT * 0.5, -Float(i) * Size.cardT * 1.25, settle)
            let p = SIMD3(0, -0.45 + rise, depth).turned(by: r)
            cards[i].isVisible = part == .emerging || isLayered
            cards[i].flip.set(.pi)
            cards[i].to = Pose(position: [p.x * free, lerp(p.y, 0, settle) + 0.35, p.z], rotation: r * free, scale: lerp(0.97, 1, settle))
            cards[i].rate = 60
            if snaps { cards[i].snap() }
        }
    }

    // MARK: The stack

    private var greeted = -1
    private var wobble: (t: Float, side: Float, pace: Float)?

    private func takeCards() {
        part = .stack
        announce()
    }

    private var topIsFaceDown: Bool { cards[gone].flip.to != 0 }

    /// In the stack a card stops short of edge-on: seen from behind, the stack would give the last card away.
    private var turnsFreely: Bool { part == .reveal && show == .shown }

    /// Done with the last card. The next pack may come.
    var isOver: Bool { part == .reveal && show == .shown && isLeaving }
    private var isLeaving = false

    private func tap() {
        guard part == .stack || part == .reveal else { return }
        if topIsFaceDown || part == .reveal { advance(1, 0, 0) } else { words.hint = "Flick for the next card" }
    }

    private func advance(_ direction: Float, _ vx: Float, _ vy: Float) {
        switch part {
        case .reveal:
            if topIsFaceDown { beginShow() } else if world.time > settledAt { isLeaving = true }
        case .stack:
            if topIsFaceDown { turn(direction) } else { putAway(direction, vx, vy) }
        default: break
        }
    }

    private func turn(_ direction: Float) {
        cards[gone].flip.x = -direction * .pi
        cards[gone].flip.to = 0
        cards[gone].flip.freq = 11
        cards[gone].flip.damp = 0.72
        world.sweepLight(0.9)
        feel(.turn)
        announce()
    }

    private func putAway(_ direction: Float, _ vx: Float, _ vy: Float) {
        let i = gone
        gone += 1
        cards[i].rate = clamp(5 + abs(vx) * 0.12, 6, 11)
        cards[i].to = Pose(position: [direction * (world.view.w / 2 + 7), 0.35 + clamp(vy * 0.12, -4, 4), 3], rotation: [0, direction * 0.5, -direction * 0.35])
        cards[i].bendTo = 1.4
        feel(.putAway)
        world.sweepLight(0.55)
        announce()
    }

    private func announce() {
        let info = cards[gone].art.info, isDown = topIsFaceDown
        // Neither the colour nor the name may give a face-down card away.
        world.tint = mix(isDown ? Colours.neutral : Colours.light(info.type), Colours.neutral, 0.45)
        words = Words(title: isDown ? "" : info.name)
        if gone == last {
            part = .reveal
            world.burst = .init(t: -1, charge: 0, colour: Colours.gold)
            world.dark = 0.45
            words.hint = "Last card. Tap to turn it over"
        } else if gone == 0 {
            words.hint = isDown ? "Tap to turn it over" : "Flick for the next card, or drag to turn it"
        } else { words.hint = "\(gone + 1) of \(cards.count)" }
    }

    private func layOut() {
        let r = SIMD3(world.lean, 0)
        for i in cards.indices where i >= gone {
            // A turning card needs half its width of room, or it cuts through the stack behind it.
            let lift = i == gone ? abs(sin(cards[i].flip.x)) * (Size.cardW / 2 + 0.2) : 0
            // The whole stack tilts as one block, which keeps the next card hidden.
            let p = SIMD3(0, 0, -Float(i - gone) * Size.cardT * 1.25 + lift).turned(by: r)
            cards[i].to = Pose(position: p + [0, 0.35, 0], rotation: r)
            cards[i].rate = 26
            cards[i].isVisible = i < gone + 5
        }
    }

    private func mayTell(_ i: Int) -> Bool { cards[i].showsFace && (i != last || world.time > settledAt) }

    /// Marks a card. A new one also wobbles, and gold flies off its edges, except for the last card, which has its own show.
    private func greet() {
        guard greeted != gone, mayTell(gone) else { return }
        greeted = gone
        let info = cards[gone].art.info
        words.mark = info.isNew ? "New" : "+\(info.coins)"
        words.isGold = info.isNew
        guard info.isNew, gone != last else { return }
        // Every card a little differently.
        wobble = (0, world.luck.unit() < 0.5 ? -1 : 1, 0.85 + world.luck.unit() * 0.3)
        world.flash = 0.35
        world.sweepLight(1.5)
        let style = Sparks.Style(size: 0.7, span: 1.1, drag: 2.6, fall: 3.5)
        for side in [-1, 1] as [Float] {
            world.emit(14, Colours.gold, style) { l in
                ([side * Size.cardW / 2, 0.35 + (l.unit() - 0.5) * Size.cardH, -0.3], [side * (2 + l.unit() * 9), (l.unit() - 0.3) * 8, l.unit() * 4])
            }
            world.emit(8, Colours.gold, style) { l in
                ([(l.unit() - 0.5) * Size.cardW, 0.35 + side * Size.cardH / 2, -0.3], [(l.unit() - 0.5) * 8, side * (2 + l.unit() * 7), l.unit() * 4])
            }
        }
    }

    private func stepStack(_ dt: Float) {
        layOut()
        for i in cards.indices where cards[i].isVisible { cards[i].step(dt) }
        greet()
        if var w = wobble {
            w.t += dt
            wobble = greeted == gone && w.t <= 1.4 ? w : nil
            let swell = w.t / 0.1
            // Two rhythms that never line up look like a card in a hand and not like a machine.
            cards[gone].shiver = [0, w.side * 0.11 * exp(-3.8 * w.t) * sin(21 * w.pace * w.t), w.side * 0.042 * exp(-4.6 * w.t) * sin(33 * w.pace * w.t)]
            cards[gone].swell = 1 + 0.05 * swell * exp(1 - swell)
        }
        for i in cards.indices {
            if mayTell(i), !cards[i].art.info.isNew { cards[i].dim += (0.4 - cards[i].dim) * ease(6, dt) }
            if i < gone, abs(cards[i].pose.position.x) > world.view.w / 2 + 6 { cards[i].isVisible = false }
        }
        if part == .reveal { stepShow(dt) }
        feelLight()
    }

    // MARK: The last card

    private enum Show { case waiting, charging, shown }
    private var show = Show.waiting, charge: Float = 0, settledAt = Float.infinity

    private func beginShow() {
        guard show == .waiting else { return }
        show = .charging
        words.hint = ""
        world.dark = 1
        feel(.charge)
    }

    private func stepShow(_ dt: Float) {
        // Read first, as it can't be while the burst is written to.
        let time = world.time
        switch show {
        case .waiting: world.burst?.charge = 0.12 + 0.1 * sin(time * 2.6)
        case .charging:
            charge += dt / 0.62
            let c = smooth(0, 1, charge)
            world.burst?.charge = c
            cards[gone].shiver.z += sin(time * 74) * 0.022 * charge
            cards[gone].swell = 1 - 0.07 * c
            // At every 60th of a second, however often the screen draws.
            if world.luck.unit() < 0.8 * dt * 60 {
                world.emit(2, Colours.gold, .init(size: 0.5, span: 0.5, drag: 0, fall: 0)) { l in
                    let a = l.unit() * 6.283
                    return ([cos(a) * 7.5, 0.35 + sin(a) * 8, 0], .zero)
                }
            }
            if charge >= 1 { turnLast() }
        case .shown:
            guard var b = world.burst else { return }
            b.t += dt
            b.charge *= exp(-3 * dt)
            b.colour = mix(b.colour, Colours.light(cards[gone].art.info.type), ease(3, dt))
            world.burst = b
        }
    }

    /// Only a holo gets the full show.
    private func turnLast() {
        let info = cards[gone].art.info, isBig = info.isHolo, colour = Colours.light(info.type)
        show = .shown
        settledAt = world.time + (isBig ? 1.2 : 0.7)
        // An odd number of half turns looks the same at rest, so extra spin can be added freely.
        cards[gone].flip.x = .pi * (isBig ? 3 : 1)
        cards[gone].flip.freq = isBig ? 6.4 : 8.5
        cards[gone].flip.damp = isBig ? 0.74 : 0.62
        cards[gone].flip.to = 0
        world.sweepLight(isBig ? 2 : 0.8)
        world.dark = isBig ? 0.35 : 0
        world.tint = colour
        world.flash = isBig ? 1 : 0.25
        world.burst?.t = 0
        world.burst?.strength = isBig ? 1 : 0.22
        world.punch.v += isBig ? 2.4 : 0.7
        if isBig { world.shake.v += 12 }
        feel(isBig ? .hit : .reveal)
        world.emit(isBig ? 150 : 24, isBig ? mix(Colours.gold, colour, 0.45) : colour, .init(size: 0.95, span: 1.7, drag: 2.6, fall: 3.5)) { l in
            let a = l.unit() * 6.283, b = l.unit() * 6.283, k = 5 + l.unit() * 20
            return ([cos(a) * 3, 0.35 + sin(a) * 4.2, -0.5], [cos(b) * k, sin(b) * k, l.unit() * 8])
        }
        words = Words(title: info.name, hint: "Drag or tilt to turn it. Tap when you are done")
    }

    private var glinted = SIMD2<Float>()
    /// A holo ticks softly each time the light has moved on over its foil.
    private func feelLight() {
        guard cards[gone].art.mask != nil, mayTell(gone) else { return }
        let by = length(world.lean - glinted)
        guard by > 0.09 else { return }
        glinted = world.lean
        feel(.glint(clamp(by * 3, 0.25, 0.6)))
    }

    // MARK: Every frame

    func step(_ dt: Float) {
        world.begin(dt, turnsStudio: part == .sealed || part == .emerging ? 0.5 : 0)
        if part == .stack || part == .reveal { stepStack(dt) }
        stepPack(dt)
        stepFlecks(dt)
        world.finish(dt)
    }

    var picture: Picture {
        var p = world.picture
        if hasPack {
            var pack = Picture.Pack(pose: packPose, tear: tear, direction: direction, hint: hint, strip: strip?.pose, isLayered: isLayered)
            // Light spills out along the torn part only.
            let edge = -direction * Size.packW * 0.44, front = direction * (clamp(tear, 0, 1) - 0.5) * Size.packW
            pack.mouth = .init(from: min(edge, front), to: max(edge, front), strength: mouth)
            p.pack = pack
        }
        p.flecks = flecks.map { Pose(position: $0.p, rotation: [$0.r, $0.r * 1.3, 0], scale: clamp($0.life * 2, 0, 1)).matrix }
        p.cards = cards.filter(\.isVisible).map(\.picture)
        return p
    }
}
