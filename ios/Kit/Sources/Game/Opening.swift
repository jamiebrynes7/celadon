import Drawing
import simd

/// The opening of one pack, from the ball on: its cards one by one, and the summary.
final class Opening {
    /// Who hears of what happens in it.
    struct Listener {
        /// This many cards, from the first, were turned over.
        var seen: (Int) -> Void
        /// The summary was reached.
        var finished: () -> Void
    }

    /// The pack's.
    let id: Int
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
    private var hasLeft = false

    /// shelf is the pack as it comes from the ball. missing has the pictures of the wrapper that couldn't be had, for which there
    /// are stand-ins.
    init(_ opened: OpenedPack, from shelf: ShelfPack, without missing: Set<Art> = [], world: World, listener: Listener) {
        id = opened.id
        self.world = world
        self.listener = listener
        let back = Art.of(opened.cardBack, without: missing, or: .plainBack)
        shelf.art = PackArt(opened.set, opened.wrapper, without: missing)
        // Another device may have turned more cards since the table was drawn.
        shelf.showProgress(cards: opened.cards.count, seen: opened.seen, cardBack: back)
        world.tint = mix(display(Colours.parse(opened.wrapper.tint)), Colours.neutral, 0.25)
        world.tilt.centre()
        hand = Hand(opened, back: back, view: world.view)
        pack = PackPhase(world: world, hand: hand, shelf: shelf)
        // All cards were seen, but the summary wasn't reached.
        if hand.gone == hand.cards.count { summarise() }
    }

    // MARK: What the player does

    /// Whether a drag turns the card further than a tilt would.
    var turnsFreely: Bool {
        switch stage {
        case let .stack(stack): stack.turnsFreely
        case let .summary(summary): summary.turnsFreely
        case .pack, .awaitingSummary: false
        }
    }

    func tap(_ p: Touch) {
        switch stage {
        case let .stack(stack): stack.tap()
        case let .summary(summary): summary.tap(p.x, p.y)
        case .pack, .awaitingSummary: break
        }
    }

    /// The speed is in points per second.
    func flick(_ direction: Float, _ vx: Float, _ vy: Float) {
        if case let .stack(stack) = stage { stack.advance(direction, vx / world.view.points, -vy / world.view.points) }
    }

    /// Presses one of the page's buttons.
    func press(_ target: Page.Button.Target) {
        switch stage {
        case let .stack(stack): if target == .top { stack.advance(1) }
        case let .summary(summary): summary.press(target)
        case .pack, .awaitingSummary: break
        }
    }

    /// Goes to the summary, and turns over all cards that are left.
    func skip() { summarise() }

    // MARK: What comes from outside

    /// The pictures of the cards are there, but for those that couldn't be had.
    func load(without missing: Set<Art> = []) { hand.load(without: missing) }

    /// The player goes back to the table. The cards that are out leave the screen, for as long as it is still stepped.
    func leave() {
        hasLeft = true
        if pack.isClosed { for i in hand.cards.indices { hand.cards[i].isVisible = false } }
        pack.drop()
        hand.clear(world.view)
    }

    // MARK: Every frame

    private func summarise() {
        switch stage {
        case .pack, .stack: break
        case .awaitingSummary, .summary: return
        }
        stage = .awaitingSummary
    }

    /// How much a tilt turns the reflections too. They turn with the pack, but not with cards.
    var turnsStudio: Float {
        switch stage {
        case .pack, .awaitingSummary: pack.state == .away ? 0 : 0.5
        case .stack, .summary: 0
        }
    }

    func step(_ dt: Float) {
        if hasLeft {
            pack.step(dt)
            return hand.step(dt)
        }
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
    }

    func draw(into p: inout Picture) {
        if let pack = pack.picture { p.packs.append(pack) }
        if !pack.holdsCards { p.cards += hand.cards.filter(\.isVisible).map(\.picture) }
    }

    var page: Page {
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
