import Drawing
import Observation

/// The game as the screens show it: what is on the tabs, what the server knows, and what follows from what, in which order (the
/// rest of web/src/game.ts). The app adds the screen and the sensors.
@MainActor @Observable
public final class GameModel {
    /// What it needs from the phone.
    public struct Phone {
        /// Fetches pictures and draws signs, so that no frame waits for them. Returns those that couldn't be had.
        var load: (Set<Art>) async -> Set<Art>
        /// Paints something quickly for those that are made from pictures of the server.
        var sketch: (Set<Art>) async -> Void
        /// Makes room, as only these will be needed.
        var drop: (_ others: Set<Art>) -> Void
        /// Makes room, as these won't be needed soon.
        var forget: (Set<Art>) -> Void
        var feel: (Feel) -> Void
        /// Tells something to whoever can't see it.
        var announce: (String) -> Void
        /// Seconds, by any clock.
        var now: () -> Double
        var wait: (_ seconds: Double) async -> Void

        public init(load: @escaping (Set<Art>) async -> Set<Art>, sketch: @escaping (Set<Art>) async -> Void, drop: @escaping (Set<Art>) -> Void, forget: @escaping (Set<Art>) -> Void, feel: @escaping (Feel) -> Void, announce: @escaping (String) -> Void, now: @escaping () -> Double, wait: @escaping (Double) async -> Void) {
            self.load = load
            self.sketch = sketch
            self.drop = drop
            self.forget = forget
            self.feel = feel
            self.announce = announce
            self.now = now
            self.wait = wait
        }
    }

    /// Long enough for VoiceOver to notice that a message went away.
    private static let blink = 0.1

    public private(set) var tab = Tabs.Kind.packs
    public private(set) var screen = Tabs.Screen.table(TablePage())
    private let session: Session
    /// The coins as they show, and what is still on its way to them.
    public private(set) var coins: (amount: Int, gain: Int?)?
    /// Goes up with every change of the coins that isn't counted.
    public private(set) var pops = 0
    /// When the server is asked for news, and when the next ticket comes.
    private var visits = Visits()
    /// Why the last question about home or the collection had no answer.
    public private(set) var problem: String?
    /// Goes up when the player can't leave the tab, so that the bar shows the right one again.
    public private(set) var refusals = 0
    private var arrivals: Arrivals
    /// Takes an old message away, so that the same one again is noticed.
    private var isPaying = false
    /// The player is on another screen. The game stands still meanwhile, and shows what is new once they are back.
    public private(set) var isCovered = false
    /// The trouble that was announced.
    @ObservationIgnored private var told: String?

    @ObservationIgnored private let server: any Server
    @ObservationIgnored private let phone: Phone
    @ObservationIgnored private var tabs: Tabs!
    @ObservationIgnored private var balance = Balance()
    /// Seconds that the game was on screen, which the coins are counted by.
    @ObservationIgnored private var played = 0.0
    /// The pictures of the pack that was opened last.
    @ObservationIgnored private var openedArt: Set<Art> = []
    /// Pictures that somebody waits for.
    @ObservationIgnored private var fetching: [Int: Set<Art>] = [:]
    @ObservationIgnored private var fetches = 0
    /// The pack that is open. The session keeps what was turned over in it.
    @ObservationIgnored private var opened: OpenedPack?

    /// home is what the server said already, if it did. seed decides how sparks fly and packs swing, and nothing else.
    public init(server: any Server, home: HomeInfo? = nil, arrivals: Arrivals, lastPages: LastPages = LastPages(), phone: Phone, view: Viewport = Viewport(), seed: UInt64, isCalm: Bool = false) {
        self.server = server
        self.arrivals = arrivals
        self.phone = phone
        let session = Session(server: server, home: home)
        self.session = session
        tabs = Tabs(view: view, seed: seed, isCalm: isCalm, lastPages: lastPages, listener: .init(
            took: { session.clearTrouble() },
            chose: { [weak self] choice in Task { await self?.open(choice) } },
            letOut: { [weak self] in Task { await self?.refresh() } },
            seen: { [weak self] count in self?.change { session.see(&$0, count) } },
            finished: { [weak self] in
                self?.change { session.finish(&$0) }
                Task { await self?.lookAhead() }
            },
            arrived: { [weak self] in self?.received($0, $1) },
            felt: phone.feel, told: phone.announce,
            wanted: { [weak self] in self?.fetch($0, $1) },
            // Once the frame is over, as whoever is done with them still counts as using them until then.
            forgot: { [weak self] arts in Task { self?.forget(arts) } }
        ))
    }

    private func change(_ change: (inout OpenedPack) -> Void) {
        guard var opened else { return }
        change(&opened)
        self.opened = opened
    }

    /// What there is, without the sets that still have to arrive.
    public var home: HomeInfo? { session.home.map(arrivals.before) }

    /// How the Todoist sync is going, or nil if the server doesn't read Todoist or hasn't answered yet.
    public var sync: SyncWords? { session.home.flatMap { home in home.sync.map { SyncWords($0, now: home.now) } } }

    /// What went wrong, for the player.
    public var trouble: String? { isPaying ? nil : session.trouble }

    /// When the next ticket comes, in words.
    public var countdown: String? { visits.countdown(at: phone.now()) }

    /// The ball has a pack, so nothing else is to be had. No view is told when this changes.
    public var isBusy: Bool { tabs.isBusy }
    public var isOpening: Bool { if case .opening = screen { true } else { false } }
    /// The colour of the open pack's wrapper, such as #2f6a5c.
    public var tint: String? { isOpening ? opened?.wrapper.tint : nil }

    // MARK: The server

    /// Whether something the player did is still on its way to the server.
    public var isSaving: Bool { session.isSaving }

    /// Waits until the server has all that the player did, or this is cancelled.
    public func finishSaving() async {
        // An opening on its way may lead to a save.
        while session.isSaving, !Task.isCancelled {
            await session.settle()
            await phone.wait(0.1)
        }
    }

    /// What may be drawn next on the table and in the store. Until a set has arrived, the store shows home as it was before it,
    /// which has other signs.
    private func art(for home: HomeInfo) -> Set<Art> { home.art.union(arrivals.before(home).art) }
    /// The same for the shelf.
    private func art(for shelf: Shelf) -> Set<Art> { CollectionPhase.art(for: shelf).union(before(shelf).map(CollectionPhase.art) ?? []) }
    private func before(_ shelf: Shelf) -> Shelf? { session.home.map { arrivals.before(shelf, $0) } }

    /// All that is drawn now or may be at any time.
    private var artInUse: Set<Art> { (session.home.map(art) ?? []).union(session.shelf.map(art) ?? []).union(tabs.collected).union(openedArt).union(fetching.values.flatMap(\.self)) }
    private func fetch(_ art: Set<Art>, _ done: @escaping (Set<Art>) -> Void) {
        fetches += 1
        let fetch = fetches
        fetching[fetch] = art
        Task {
            done(await phone.load(art))
            fetching[fetch] = nil
        }
    }
    private func forget(_ art: Set<Art>) {
        let unused = art.subtracting(artInUse)
        if !unused.isEmpty { phone.forget(unused) }
    }

    /// Runs for as long as the player looks at the app, until it is cancelled: new packs, tickets and coins appear by themselves.
    public func live() async {
        var hasJustCome = true
        while !Task.isCancelled {
            // On its own, because the player may leave before the answer is there.
            if hasJustCome || visits.isDue(at: phone.now()) {
                await Task {
                    await refresh()
                    await fetchShelfAhead()
                }.value
            }
            hasJustCome = false
            await phone.wait(1)
        }
    }

    /// Asks the server for home, unless that is about to change or can't be seen.
    public func refresh() async {
        guard !tabs.isBusy, !tabs.isOpening else { return }
        await ask()
        await showHome()
    }

    private func ask() async {
        visits.asked(at: phone.now())
        do {
            if try await session.refresh(), let home = session.home { visits.answered(home, at: phone.now()) }
            if tab == .collection { try await session.refreshShelf() }
            problem = nil
        } catch {
            visits.failed(at: phone.now())
            problem = server.words(for: error)
        }
    }

    /// The collection is there at once when the player first turns to it. If that fails, it is asked for then.
    private func fetchShelfAhead() async {
        guard session.shelf == nil, session.home != nil, (try? await session.refreshShelf()) == true, let shelf = session.shelf else { return }
        // The player may have turned to it meanwhile, and this has overtaken what they asked for.
        if tab == .collection { return await showHome() }
        _ = await phone.load(art(for: shelf))
    }

    /// Shows on the tab what this phone knows of. A set that was unlocked shows once it arrives in the store.
    private func showHome() async {
        guard let home = session.home, !tabs.isOpening, !isCovered else { return }
        balance.show(home.coins, at: played, isCalm: tabs.isCalm)
        // Before the pictures load, as the player may leave meanwhile.
        if tab == .store { arrivals.answer(home) }
        if tab == .collection { return await showShelf(home) }
        let tab = tab, missing = await phone.load(art(for: home))
        // The ball may have taken a pack while the pictures loaded, the player may have left the tab, and newer news may be there.
        guard session.home == home, self.tab == tab, !tabs.isOpening, !tabs.isBusy, !isCovered else { return }
        if tab == .packs, arrivals.isCalling(home), !tabs.isHeld { return turn(to: .store) }
        tabs.show(arrivals.before(home), without: missing)
        if tab == .store, let gift = arrivals.of(home).first { tabs.receive(gift, without: missing) }
    }

    /// Icons and logos may come later. Until then a new shelf does without, and a binder that changes stays as it is.
    private func showShelf(_ home: HomeInfo) async {
        guard let shelf = session.shelf else { return }
        let art = art(for: shelf)
        if case let .collection(page) = tabs.screen, page.isThere {
            if !art.isSubset(of: tabs.collected) { _ = await phone.load(art) }
        } else { await phone.sketch(art) }
        guard session.home == home, session.shelf == shelf, tab == .collection, !tabs.isOpening, !isCovered else { return }
        tabs.show(arrivals.before(home), before(shelf))
        _ = await phone.load(art)
    }

    /// If the player left before there was anything to see, the set arrives when they are back in the store.
    private func received(_ set: String, _ isSeen: Bool) {
        if isSeen { arrivals.saw(set) }
        Task { await showHome() }
    }

    /// While the player looks at the summary, so that the next tab is right when they get there.
    private func lookAhead() async {
        await ask()
        // The player may have left it meanwhile, and this has overtaken what the tab asked for.
        guard tabs.isOpening else { return await showHome() }
        if let home = session.home { _ = await phone.load(art(for: home)) }
    }

    private func open(_ choice: Session.Choice) async {
        guard let opened = try? await session.open(choice) else { return tabs.refuse() }
        openedArt = opened.wrapperArt.union(opened.cardArt)
        phone.drop(artInUse)
        let cards = Task { await phone.load(opened.cardArt) }
        let missing = await phone.load(opened.wrapperArt)
        self.opened = opened
        tabs.answer(opened, without: missing)
        tabs.load(opened.id, without: await cards.value)
    }

    /// Takes the pack that the player looks at in the store.
    public func pay(with payment: Payment) async {
        guard let pack = tabs.frontPack, session.canPay(payment) else { return }
        let start = phone.now()
        isPaying = true
        let isSold = await session.take(pack, with: payment)
        if !isSold { await phone.wait(max(0, start + GameModel.blink - phone.now())) }
        isPaying = false
        if isSold {
            tabs.sold(pack)
            phone.announce("The \(pack.set.name) pack with \(pack.wrapper.name) is under Packs")
            await showHome()
        }
        await refresh()
    }

    // MARK: The player

    /// Goes to another tab. While the ball has a pack the player can't, and that goes on to its end at once.
    public func turn(to tab: Tabs.Kind) {
        guard tab != self.tab, !tabs.isOpening else { return }
        guard makeWay() else { return refusals += 1 }
        tabs.turn(to: tab)
        publish()
        Task {
            await showHome()
            await refresh()
        }
    }

    /// The player tapped a notification, which leads to the store, also from behind another screen. It interrupts neither an
    /// opening nor the ball while it has a pack. Returns whether the store is there now.
    public func visitStore() -> Bool {
        guard !tabs.isBusy, !tabs.isOpening else { return false }
        uncover()
        turn(to: .store)
        return true
    }

    /// Another screen is about to cover the game, which then stands still. Returns whether it may.
    public func cover() -> Bool {
        isCovered = makeWay()
        return isCovered
    }

    /// The player is back from that screen.
    public func uncover() {
        guard isCovered else { return }
        isCovered = false
        Task { await showHome() }
    }

    private func makeWay() -> Bool {
        guard !tabs.isBusy else {
            tabs.skip()
            return false
        }
        tabs.letGo()
        session.clearTrouble()
        return true
    }

    /// Leaves the opening for the packs, or for the store if a set arrives there. An opening that isn't over can be carried on with.
    public func close() {
        guard tabs.isOpening else { return }
        balance.countNext()
        tabs.leaveOpening(to: arrivals.of(session.home).isEmpty ? .packs : .store)
        opened = nil
        publish()
        Task {
            await showHome()
            await refresh()
        }
    }

    public func down(_ p: Touch) { tabs.down(p) }
    public func move(_ p: Touch) { tabs.move(p) }
    public func up(_ p: Touch, isCancelled: Bool = false) { tabs.up(p, isCancelled: isCancelled) }
    public func press(_ target: Page.Button.Target) { tabs.press(target) }
    public func reveal(_ target: Page.Button.Target) { tabs.reveal(target) }
    public func skip() { tabs.skip() }

    // MARK: Every frame

    /// The player may ask their phone for less motion at any time.
    public var isCalm: Bool {
        get { tabs.isCalm }
        set { tabs.isCalm = newValue }
    }
    public func resize(_ view: Viewport) { tabs.resize(view) }
    /// Which way is down in the phone's axes, and when that was, in seconds.
    public func tilt(gravity: SIMD3<Float>, at time: Double) {
        if isFollowing { tabs.tilt(gravity: gravity, at: time) }
    }
    /// Whether the sensor is needed now.
    public var isFollowing: Bool { isTilting && !isCovered }
    /// Whether everything follows the phone. Off, a finger still turns a card.
    public var isTilting = true {
        didSet { if !isTilting { tabs.stopTilting() } }
    }

    public func step(_ dt: Double) {
        guard !isCovered else { return }
        tabs.trouble = trouble
        tabs.step(Float(dt))
        played += dt
        publish()
    }

    /// Nothing moves but the dust in the air.
    public var isResting: Bool { tabs.isResting }
    public var picture: Picture { tabs.picture }

    /// Tells the screens what has changed, and only that. Trouble is also told to whoever can't see it.
    private func publish() {
        if tab != tabs.tab { tab = tabs.tab }
        if screen != tabs.screen { screen = tabs.screen }
        if told != trouble {
            told = trouble
            if let trouble { phone.announce(trouble) }
        }
        balance.settle(at: played)
        if pops != balance.pops { pops = balance.pops }
        let shown = balance.shown(at: played)
        if coins?.amount != shown?.amount || coins?.gain != shown?.gain { coins = shown }
    }
}
