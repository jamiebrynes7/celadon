import Drawing
import simd

/// What is drawn on the tabs: the collection, the table with the ball, the store, and the opening that a pack on the table leads to
/// and back from (its part of web/src/game.ts). One has it all, because a tab slides away as the next one comes, and the cards of an
/// opening fall over any. It knows nothing of the screen, the clock, the sensors or the network: whoever plays it hands in time,
/// fingers, answers and pictures, and draws what comes out.
public final class Tabs {
    public enum Kind: Hashable, Sendable { case collection, packs, store }

    /// Who hears of what happens on it.
    public struct Listener {
        /// The player has turned to something else than what went wrong before.
        var took: () -> Void
        /// The ball has this pack. answer or refuse must follow.
        var chose: (Session.Choice) -> Void
        /// The ball has let the pack out again.
        var letOut: () -> Void
        /// This many cards of the pack, from the first, were turned over.
        var seen: (Int) -> Void
        /// The summary was reached.
        var finished: () -> Void
        /// The store has shown how this set arrives. Or the player left before there was anything to see, if isSeen is false.
        var arrived: (_ set: String, _ isSeen: Bool) -> Void
        var felt: (Feel) -> Void
        /// What a player who can't see it has to be told.
        var told: (String) -> Void
        /// These pictures are wanted soon. done must follow, with those that couldn't be had.
        var wanted: (Set<Art>, _ done: @escaping (_ missing: Set<Art>) -> Void) -> Void
        /// These were of use for a while only, though something else may still need them.
        var forgot: (Set<Art>) -> Void

        public init(took: @escaping () -> Void, chose: @escaping (Session.Choice) -> Void, letOut: @escaping () -> Void, seen: @escaping (Int) -> Void, finished: @escaping () -> Void, arrived: @escaping (String, Bool) -> Void, felt: @escaping (Feel) -> Void, told: @escaping (String) -> Void, wanted: @escaping (Set<Art>, @escaping (Set<Art>) -> Void) -> Void, forgot: @escaping (Set<Art>) -> Void) {
            self.took = took
            self.chose = chose
            self.letOut = letOut
            self.seen = seen
            self.finished = finished
            self.arrived = arrived
            self.felt = felt
            self.told = told
            self.wanted = wanted
            self.forgot = forgot
        }
    }

    /// The words and buttons of what has the screen.
    public enum Screen: Equatable, Sendable { case collection(CollectionPage), table(TablePage), store(StorePage), opening(Page) }

    /// The seconds that cards take to leave the screen.
    private static let leaves: Float = 0.9

    private let world: World, listener: Listener, home: HomePhase, store: StorePhase, collection: CollectionPhase
    /// The tab that is there, also while an opening covers it.
    public private(set) var tab = Kind.packs
    /// What the server answered, until the ball bursts. If the pictures of its cards come before that, loaded has those that
    /// couldn't be had.
    private var answer: (opened: OpenedPack, missing: Set<Art>, loaded: Set<Art>?)?
    private var opening: Opening?
    /// The one before, whose cards are on their way off the screen, and for how long already.
    private var leaving: (opening: Opening, t: Float)?
    /// holds means that the finger has something on the table or in the store, so that it doesn't tilt everything.
    private var press: (press: Press, holds: Bool)?

    /// seed decides how sparks fly, and nothing else.
    public init(view: Viewport, seed: UInt64, isCalm: Bool = false, lastPages: LastPages = LastPages(), listener: Listener) {
        self.listener = listener
        world = World(view: view, seed: seed, isCalm: isCalm, feel: listener.felt)
        home = HomePhase(world: world, onTake: listener.took, onChoose: listener.chose)
        store = StorePhase(world: world, onTake: listener.took, onArrived: listener.arrived, onTell: listener.told)
        collection = CollectionPhase(world: world, gallery: Gallery(fetch: listener.wanted, forget: listener.forgot), lastPages: lastPages, onTell: listener.told)
        home.enter()
    }

    /// What the tab shows, unless an opening covers it.
    private var phase: any TabPhase {
        switch tab {
        case .collection: collection
        case .packs: home
        case .store: store
        }
    }

    // MARK: What the player does

    public func down(_ p: Touch) {
        guard press == nil else { return }
        press = (Press(p), opening == nil && phase.down(world.view.at(p.x, p.y)))
    }

    public func move(_ p: Touch) {
        guard press != nil else { return }
        press!.press.move(p)
        let (press, holds) = press!
        if holds {
            phase.move(world.view.at(p.x, p.y), dx: press.dx, dy: press.dy)
            return
        }
        world.tiltY.to = opening?.turnsFreely ?? phase.turnsFreely ? press.dx * 0.0105 : 1.15 * tanh(press.dx * 0.0068)
        world.tiltX.to = 0.95 * tanh(press.dy * 0.0062)
    }

    /// isCancelled means that the system took the finger away, as for a phone call.
    public func up(_ p: Touch, isCancelled: Bool = false) {
        guard let (before, holds) = press else { return }
        var press = before
        self.press = nil
        if holds { phase.up(isCancelled: isCancelled) }
        world.release()
        guard !isCancelled else { return }
        switch press.lift(p) {
        case .tap: if let opening { opening.tap(p) } else { phase.tap(world.view.at(p.x, p.y)) }
        case let .flick(direction, vx, vy): opening?.flick(direction, vx, vy)
        case .drag: break
        }
    }

    /// Presses one of the buttons over what is drawn.
    public func press(_ target: Page.Button.Target) { if let opening { opening.press(target) } else { phase.press(target) } }

    /// Brings a pack on the table or in the store into view.
    public func reveal(_ target: Page.Button.Target) { if opening == nil { phase.reveal(target) } }

    /// Goes on to the burst of the ball, or to the summary of an opening, which turns over all cards that are left.
    public func skip() { if let opening { opening.skip() } else { home.skip() } }

    /// Goes to another tab. show must follow. While the ball has a pack or an opening is there, the player stays.
    public func turn(to tab: Kind) {
        guard tab != self.tab, opening == nil, !home.isBusy else { return }
        letGo()
        enter(tab)
    }

    private func enter(_ tab: Kind) {
        self.tab = tab
        for other in tabs where other !== phase { other.leave(for: tab) }
        phase.enter()
    }

    private var tabs: [any TabPhase] { [collection, home, store] }

    /// Back to the table, or to the store. show must follow. An opening that isn't over can be carried on with.
    public func leaveOpening(to tab: Kind = .packs) {
        guard let opening else { return }
        letGo()
        opening.leave()
        leaving = (opening, 0)
        self.opening = nil
        world.calm()
        enter(tab)
    }

    /// Something else covers the tab, so whatever the player holds goes back to its place.
    public func letGo() {
        press = nil
        world.release()
        if !home.isBusy { phase.putBack() }
    }

    // MARK: What comes from outside

    /// The ball has a pack, so what the server says about home is about to change.
    public var isBusy: Bool { home.isBusy }
    public var isOpening: Bool { opening != nil }
    /// The player has a pack in their hand, so they can't be called away.
    public var isHeld: Bool { home.isHeld }

    /// Shows what there is on the tab. missing has the pictures that couldn't be had, for which there are stand-ins.
    public func show(_ home: HomeInfo, _ shelf: Shelf? = nil, without missing: Set<Art> = []) {
        guard opening == nil, !self.home.isBusy else { return }
        phase.show(Known(home: home, shelf: shelf), without: missing)
    }

    /// The pictures that the collection has now.
    public var collected: Set<Art> { collection.art }

    /// Shows in the store how a set arrives, of which this is the gift, unless one is arriving already. The listener hears of it once it is over.
    public func receive(_ gift: WaitingPack, without missing: Set<Art> = []) { store.receive(gift, without: missing) }

    /// The pack that the player looks at in the store.
    public var frontPack: FrontPack? { store.frontPack }

    /// A pack of the store is the player's.
    public func sold(_ pack: FrontPack) { store.sold(pack) }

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
        didSet {
            home.trouble = trouble
            store.trouble = trouble
        }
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

    /// The phone is no longer followed, until the next tilt.
    public func stopTilting() { world.tilt.stop() }

    // MARK: Every frame

    public func step(_ dt: Float) {
        world.begin(dt, turnsStudio: opening?.turnsStudio ?? 0.3)
        for tab in tabs { tab.step(dt) }
        if home.letsOut() { listener.letOut() } else if home.isCaught { present() }
        opening?.step(dt)
        if let (opening, t) = leaving {
            opening.step(dt)
            leaving = t + dt < Tabs.leaves ? (opening, t + dt) : nil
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
    public var isResting: Bool { opening == nil && leaving == nil && press == nil && tabs.allSatisfy(\.isResting) && world.isResting }

    public var picture: Picture {
        var p = world.picture
        for tab in tabs { tab.draw(into: &p) }
        leaving?.opening.draw(into: &p)
        opening?.draw(into: &p)
        return p
    }

    public var screen: Screen {
        if let opening { return .opening(opening.page) }
        return phase.screen
    }
}
