import Drawing
import simd

/// The opening of one pack: its wrapper, its cards one by one, and the summary. It knows nothing of the screen, the clock,
/// the sensors or the network: whoever plays it hands in time, fingers and pictures, and draws what comes out.
public final class Opening {
    /// Who hears of what happens in it.
    public struct Listener {
        /// This many cards, from the first, were turned over.
        var seen: (Int) -> Void
        /// The summary was reached.
        var finished: () -> Void
        var felt: (Feel) -> Void

        public init(seen: @escaping (Int) -> Void, finished: @escaping () -> Void, felt: @escaping (Feel) -> Void) {
            self.seen = seen
            self.finished = finished
            self.felt = felt
        }
    }

    private let world: World, hand: Hand, listener: Listener
    private let pack: PackPhase
    private enum Stage {
        /// The cards are still in the wrapper.
        case pack
        case stack(StackPhase)
        /// The player is done with the cards, or skipped them. The summary comes once the pictures are there.
        case awaitingSummary
        case summary(SummaryPhase)
    }
    /// What the player's hand is on. The wrapper may still be falling out of view meanwhile.
    private var stage = Stage.pack
    private var press: Press?

    /// The pictures to load before it begins.
    public static func wrapperArt(of opened: OpenedPack) -> [Art] {
        [opened.wrapper.front, opened.wrapper.back, opened.cardBack].compactMap { $0.map(Art.image) }
    }

    /// Those of its cards, to hand in with load. It doesn't hold anything up until they are out of the wrapper.
    public static func cardArt(of opened: OpenedPack) -> [Art] {
        opened.cards.flatMap { [$0.image.map(Art.image), $0.mask.map(Art.mask)].compactMap(\.self) }
    }

    /// missing has the pictures of the wrapper that couldn't be had, for which there are stand-ins.
    public init(_ opened: OpenedPack, missing: Set<Art> = [], view: Viewport, seed: UInt64, isCalm: Bool = false, listener: Listener) {
        self.listener = listener
        let wrapper = opened.wrapper, tint = Colours.parse(wrapper.tint)
        func art(_ path: String?, or standIn: Art) -> Art {
            guard let image = path.map(Art.image), !missing.contains(image) else { return standIn }
            return image
        }
        func plain(isBack: Bool) -> Art { .plainWrapper(set: opened.set.name, name: wrapper.name, colour: tint, isBack: isBack) }
        world = World(view: view, seed: seed, isCalm: isCalm, feel: listener.felt)
        world.tint = mix(display(tint), Colours.neutral, 0.25)
        hand = Hand(opened, back: art(opened.cardBack, or: .plainBack), view: view)
        pack = PackPhase(world: world, hand: hand, front: art(wrapper.front, or: plain(isBack: false)), back: art(wrapper.back, or: plain(isBack: true)))
        // All cards were seen, but the summary wasn't reached.
        if hand.gone == hand.cards.count { summarise() }
    }

    // MARK: What the player does

    public func down(_ p: Touch) {
        if press == nil { press = Press(p) }
    }

    public func move(_ p: Touch) {
        guard var press else { return }
        press.move(p)
        self.press = press
        let turnsFreely = switch stage {
        case let .stack(stack): stack.turnsFreely
        case let .summary(summary): summary.turnsFreely
        case .pack, .awaitingSummary: false
        }
        world.tiltY.to = turnsFreely ? press.dx * 0.0105 : 1.15 * tanh(press.dx * 0.0068)
        world.tiltX.to = 0.95 * tanh(press.dy * 0.0062)
    }

    /// isCancelled means that the system took the finger away, as for a phone call.
    public func up(_ p: Touch, isCancelled: Bool = false) {
        guard var press else { return }
        self.press = nil
        world.release()
        guard !isCancelled else { return }
        switch press.lift(p) {
        case .tap:
            switch stage {
            case let .stack(stack): stack.tap()
            case let .summary(summary): summary.tap(p.x, p.y)
            case .pack, .awaitingSummary: break
            }
        case let .flick(direction, vx, vy):
            if case let .stack(stack) = stage { stack.advance(direction, vx / world.view.points, -vy / world.view.points) }
        case .drag: break
        }
    }

    /// Presses one of the page's buttons.
    public func press(_ target: Page.Button.Target) {
        switch stage {
        case let .stack(stack): if target == .top { stack.advance(1) }
        case let .summary(summary): summary.press(target)
        case .pack, .awaitingSummary: break
        }
    }

    /// Goes to the summary, and turns over all cards that are left.
    public func skip() { summarise() }

    // MARK: What comes from outside

    /// The pictures of the cards are there, but for those that couldn't be had.
    public func load(without missing: Set<Art> = []) { hand.load(without: missing) }

    /// The screen may change its size.
    public func resize(_ view: Viewport) { world.view = view }

    /// Which way is down in the phone's axes, and when that was, in seconds.
    public func tilt(gravity: SIMD3<Float>, at time: Double) { world.tilt.follow(gravity: gravity, at: time) }

    // MARK: Every frame

    private func summarise() {
        switch stage {
        case .pack, .stack: break
        case .awaitingSummary, .summary: return
        }
        stage = .awaitingSummary
    }

    public func step(_ dt: Float) {
        // The reflections turn with the pack, but not with cards.
        let turnsStudio = switch stage {
        case .pack, .awaitingSummary: pack.state != .away
        case .stack, .summary: false
        }
        world.begin(dt, turnsStudio: turnsStudio ? 0.5 : 0)
        if case .awaitingSummary = stage, hand.isLoaded {
            pack.drop()
            stage = .summary(SummaryPhase(world: world, hand: hand))
            // Not before: whoever leaves while the pictures are loading hasn't seen the cards, and can carry on.
            listener.finished()
        }
        pack.step(dt)
        if case .pack = stage, pack.state == .away {
            stage = .stack(StackPhase(world: world, hand: hand, onTurned: { [listener] in listener.seen($0) }, onDone: { [weak self] in self?.summarise() }))
        }
        switch stage {
        case let .stack(stack): stack.step(dt)
        case let .summary(summary): summary.step(dt)
        case .pack, .awaitingSummary: break
        }
        world.finish(dt)
    }

    public var view: Viewport { world.view }

    public var picture: Picture {
        var p = world.picture
        p.pack = pack.picture
        if !pack.holdsCards { p.cards = hand.cards.filter(\.isVisible).map(\.picture) }
        return p
    }

    public var page: Page {
        var page = Page()
        page.canLeave = true
        page.canSkip = true
        switch stage {
        case .pack: if pack.isHeldUp { page.hint = "Loading cards" }
        case let .stack(stack):
            page.title = stack.title
            page.mark = stack.mark
            page.hint = stack.hint
            page.buttons = [.init(id: .top, label: stack.button, over: hand.cards[hand.gone].to, view: world.view)]
        case .awaitingSummary:
            page.canSkip = false
            if !hand.isLoaded { page.hint = "Loading cards" }
        case let .summary(summary):
            page.canSkip = false
            page.canLeave = false
            summary.fill(&page)
        }
        return page
    }
}
