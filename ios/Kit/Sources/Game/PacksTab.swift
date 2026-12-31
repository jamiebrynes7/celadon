import Drawing
import simd

/// The Packs tab: the table with the ball, and the opening that a pack on it leads to and back from (its part of
/// web/src/game.ts). It knows nothing of the screen, the clock, the sensors or the network: whoever plays it hands in time,
/// fingers, answers and pictures, and draws what comes out.
public final class PacksTab {
    /// Who hears of what happens on it.
    public struct Listener {
        /// The player has taken a pack in their hand.
        var took: () -> Void
        /// The ball has this pack. answer or refuse must follow.
        var chose: (Session.Choice) -> Void
        /// The ball has let the pack out again.
        var letOut: () -> Void
        /// This many cards of the pack, from the first, were turned over.
        var seen: (Int) -> Void
        /// The summary was reached.
        var finished: () -> Void
        var felt: (Feel) -> Void

        public init(took: @escaping () -> Void, chose: @escaping (Session.Choice) -> Void, letOut: @escaping () -> Void, seen: @escaping (Int) -> Void, finished: @escaping () -> Void, felt: @escaping (Feel) -> Void) {
            self.took = took
            self.chose = chose
            self.letOut = letOut
            self.seen = seen
            self.finished = finished
            self.felt = felt
        }
    }

    /// The words and buttons of what has the screen.
    public enum Screen: Equatable, Sendable { case table(TablePage), opening(Page) }

    /// The seconds that cards take to leave the screen.
    private static let leaves: Float = 0.9

    private let world: World, listener: Listener, home: HomePhase
    /// What the server answered, until the ball bursts. If the pictures of its cards come before that, loaded has those that
    /// couldn't be had.
    private var answer: (opened: OpenedPack, missing: Set<Art>, loaded: Set<Art>?)?
    private var opening: Opening?
    /// The one before, whose cards are on their way off the screen, and for how long already.
    private var leaving: (opening: Opening, t: Float)?
    /// holds means that the finger has something on the table, so that it doesn't tilt everything.
    private var press: (press: Press, holds: Bool)?

    /// seed decides how sparks fly, and nothing else.
    public init(view: Viewport, seed: UInt64, isCalm: Bool = false, listener: Listener) {
        self.listener = listener
        world = World(view: view, seed: seed, isCalm: isCalm, feel: listener.felt)
        home = HomePhase(world: world, onTake: listener.took, onChoose: listener.chose)
        home.enter()
    }

    // MARK: What the player does

    public func down(_ p: Touch) {
        if press == nil { press = (Press(p), opening == nil && home.down(world.view.at(p.x, p.y))) }
    }

    public func move(_ p: Touch) {
        guard press != nil else { return }
        press!.press.move(p)
        let (press, holds) = press!
        if holds { return home.move(world.view.at(p.x, p.y), dx: press.dx, dy: press.dy) }
        world.tiltY.to = opening?.turnsFreely == true ? press.dx * 0.0105 : 1.15 * tanh(press.dx * 0.0068)
        world.tiltX.to = 0.95 * tanh(press.dy * 0.0062)
    }

    /// isCancelled means that the system took the finger away, as for a phone call.
    public func up(_ p: Touch, isCancelled: Bool = false) {
        guard let (before, holds) = press else { return }
        var press = before
        self.press = nil
        if holds { home.up(isCancelled: isCancelled) }
        world.release()
        guard !isCancelled else { return }
        switch press.lift(p) {
        case .tap: if let opening { opening.tap(p) } else { home.tap(world.view.at(p.x, p.y)) }
        case let .flick(direction, vx, vy): opening?.flick(direction, vx, vy)
        case .drag: break
        }
    }

    /// Presses one of the buttons over what is drawn.
    public func press(_ target: Page.Button.Target) { if let opening { opening.press(target) } else { home.press(target) } }

    /// Brings a pack on the table into view.
    public func reveal(_ target: Page.Button.Target) { if opening == nil { home.reveal(target) } }

    /// Goes on to the burst of the ball, or to the summary of an opening, which turns over all cards that are left.
    public func skip() { if let opening { opening.skip() } else { home.skip() } }

    /// Back to the table. show must follow. An opening that isn't over can be carried on with.
    public func leaveOpening() {
        guard let opening else { return }
        letGo()
        opening.leave()
        leaving = (opening, 0)
        self.opening = nil
        home.enter()
    }

    /// Something else covers the tab, so whatever the player holds goes back to its place.
    public func letGo() {
        press = nil
        world.release()
        if !home.isBusy { home.putBack() }
    }

    // MARK: What comes from outside

    /// The ball has a pack, so what the server says about home is about to change.
    public var isBusy: Bool { home.isBusy }
    public var isOpening: Bool { opening != nil }

    /// Shows what there is on the table. missing has the pictures that couldn't be had, for which there are stand-ins.
    public func show(_ info: HomeInfo, without missing: Set<Art> = []) {
        if opening == nil, !home.isBusy { home.show(info, without: missing) }
    }

    /// The server opened the pack in the ball. missing has the pictures of its wrapper that couldn't be had.
    public func answer(_ opened: OpenedPack, without missing: Set<Art> = []) {
        guard home.isBusy else { return }
        answer = (opened, missing, nil)
        home.answer()
    }

    /// The server didn't open it.
    public func refuse() { home.refuse() }

    /// The pictures of an opened pack's cards are there, but for those that couldn't be had. The player may have left it
    /// meanwhile, and be in another one.
    public func load(_ pack: Int, without missing: Set<Art> = []) {
        if answer?.opened.id == pack { answer?.loaded = missing } else if opening?.id == pack { opening?.load(without: missing) }
    }

    /// What went wrong, in words. The table says so once the ball has let the pack out.
    public var trouble: String? {
        get { home.trouble }
        set { home.trouble = newValue }
    }

    /// The player may ask their phone for less motion at any time. The timeline of a catch goes on as it began, and its
    /// effects follow at once.
    public var isCalm: Bool {
        get { world.isCalm }
        set { world.isCalm = newValue }
    }

    /// The screen may change its size.
    public func resize(_ view: Viewport) { world.view = view }

    /// Which way is down in the phone's axes, and when that was, in seconds.
    public func tilt(gravity: SIMD3<Float>, at time: Double) { world.tilt.follow(gravity: gravity, at: time) }

    // MARK: Every frame

    public func step(_ dt: Float) {
        world.begin(dt, turnsStudio: opening?.turnsStudio ?? 0.3)
        home.step(dt)
        if home.letsOut() { listener.letOut() } else if home.isCaught { present() }
        opening?.step(dt)
        if let (opening, t) = leaving {
            opening.step(dt)
            leaving = t + dt < PacksTab.leaves ? (opening, t + dt) : nil
        }
        world.finish(dt)
    }

    /// The opening takes over from the ball.
    private func present() {
        guard let (opened, missing, loaded) = answer, let shelf = home.handOver() else { return }
        answer = nil
        leaving = nil
        opening = Opening(opened, from: shelf, without: missing, world: world, listener: .init(seen: listener.seen, finished: listener.finished))
        if let loaded { opening?.load(without: loaded) }
    }

    /// Whether nothing moves but the dust in the air, so that fewer frames will do.
    public var isResting: Bool { opening == nil && leaving == nil && press == nil && home.isResting && world.isResting }

    public var picture: Picture {
        var p = world.picture
        home.draw(into: &p)
        leaving?.opening.draw(into: &p)
        opening?.draw(into: &p)
        return p
    }

    public var screen: Screen { opening.map { .opening($0.page) } ?? .table(home.page) }
}
