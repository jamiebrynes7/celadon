import Client
import Drawing
import Game
import Observation
import QuartzCore
import Rendering
import UIKit

/// Ties the Packs tab to the screen, the sensor, the player's hand and the server.
@Observable
final class PacksModel {
    private(set) var screen: PacksTab.Screen
    let session: Session
    /// The coins as they show, and what is still on its way to them.
    private(set) var coins: (amount: Int, gain: Int?)?
    /// Goes up with every change of the coins that isn't counted.
    private(set) var pops = 0
    /// When the server is asked for news, and when the next ticket comes.
    private(set) var visits = Visits()
    /// Why the last question about home had no answer.
    private(set) var problem: String?

    /// It stands still, for a scene to have its picture taken.
    @ObservationIgnored var isFrozen = false

    let renderer: Renderer
    private let server: RemoteServer, pictures: Pictures, motion: MotionSensor, haptics: Haptics
    @ObservationIgnored private var tab: PacksTab!
    @ObservationIgnored private var balance = Balance()
    /// Seconds that the tab was on screen, which the coins are counted by.
    @ObservationIgnored private var played = 0.0
    /// The pack that is open. The session keeps what was turned over in it.
    @ObservationIgnored private var opened: OpenedPack?
    @ObservationIgnored private var last: CFTimeInterval = 0
    /// The screen as it was last drawn.
    @ObservationIgnored private(set) var view = Viewport()
    /// How much of the bottom the tabs cover while they are there.
    @ObservationIgnored private var tabs: Float?

    /// seed decides how sparks fly, and nothing else.
    init(server: RemoteServer, session: Session, pictures: Pictures, renderer: Renderer, motion: MotionSensor, haptics: Haptics, seed: UInt64) {
        self.server = server
        self.session = session
        self.pictures = pictures
        self.renderer = renderer
        self.motion = motion
        self.haptics = haptics
        screen = .table(TablePage())
        tab = PacksTab(view: Viewport(), seed: seed, isCalm: UIAccessibility.isReduceMotionEnabled, listener: .init(
            took: { session.clearTrouble() },
            chose: { [weak self] choice in Task { await self?.open(choice) } },
            letOut: { [weak self] in Task { await self?.refresh() } },
            seen: { [weak self] count in self?.change { session.see(&$0, count) } },
            finished: { [weak self] in
                self?.change { session.finish(&$0) }
                Task { await self?.lookAhead() }
            },
            felt: { haptics.play($0) }
        ))
    }

    private func change(_ change: (inout OpenedPack) -> Void) {
        guard var opened else { return }
        change(&opened)
        self.opened = opened
    }

    /// The ball has a pack, so nothing else is to be had. No view is told when this changes.
    var isBusy: Bool { tab.isBusy }
    var isOpening: Bool { if case .opening = screen { true } else { false } }
    /// The colour of the open pack's wrapper, such as #2f6a5c.
    var tint: String? { isOpening ? opened?.wrapper.tint : nil }

    // MARK: The server

    /// Runs for as long as the tab is on screen, until it is cancelled: new packs, tickets and coins appear by themselves.
    func live() async {
        haptics.prepare()
        var hasJustCome = true
        while !Task.isCancelled {
            // On its own, because the player may leave before the answer is there.
            if hasJustCome || visits.isDue(at: now) { await Task { await refresh() }.value }
            hasJustCome = false
            try? await Task.sleep(for: .seconds(1))
        }
    }

    /// Runs for as long as the tab is on screen too. It is on its own, because live may still wait for an answer after the
    /// player has left, and would then switch the sensor off for the next visit.
    func followTilt() async {
        motion.start()
        defer { motion.stop() }
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(3600)) }
    }

    private var now: Double { Date.now.timeIntervalSinceReferenceDate }

    /// Asks the server for home, unless that is about to change or can't be seen.
    func refresh() async {
        guard !tab.isBusy, !tab.isOpening else { return }
        await ask()
        await showHome()
    }

    private func ask() async {
        visits.asked(at: now)
        do {
            if try await session.refresh(), let home = session.home { visits.answered(home, at: now) }
            problem = nil
        } catch {
            visits.failed(at: now)
            problem = server.problem(error).words
        }
    }

    /// Puts on the table what this phone knows of.
    private func showHome() async {
        guard let home = session.home, !tab.isOpening else { return }
        balance.show(home.coins, at: played, isCalm: tab.isCalm)
        let missing = await load(home.art, from: pictures, into: renderer.textures)
        // The ball may have taken a pack while the pictures loaded, and newer news may be there.
        if session.home == home { tab.show(home, without: missing) }
    }

    /// While the player looks at the summary, so that the table is right when they are back.
    private func lookAhead() async {
        await ask()
        if let home = session.home { _ = await load(home.art, from: pictures, into: renderer.textures) }
    }

    private func open(_ choice: Session.Choice) async {
        haptics.prepare()
        guard let opened = try? await session.open(choice) else { return tab.refuse() }
        let textures = renderer.textures, pictures = pictures
        textures.drop(allBut: opened.wrapperArt.union(opened.cardArt).union(session.home?.art ?? []))
        let cards = Task { await load(opened.cardArt, from: pictures, into: textures) }
        let missing = await load(opened.wrapperArt, from: pictures, into: textures)
        self.opened = opened
        tab.answer(opened, without: missing)
        tab.load(opened.id, without: await cards.value)
    }

    /// Back to the table. An opening that isn't over can be carried on with.
    func close() {
        guard tab.isOpening else { return }
        balance.countNext()
        tab.leaveOpening()
        opened = nil
        publish()
        Task {
            await showHome()
            await refresh()
        }
    }

    // MARK: The player

    func down(_ p: Touch) { tab.down(p) }
    func move(_ p: Touch) { tab.move(p) }
    func up(_ p: Touch, isCancelled: Bool) { tab.up(p, isCancelled: isCancelled) }
    func press(_ target: Page.Button.Target) { tab.press(target) }
    func reveal(_ target: Page.Button.Target) { tab.reveal(target) }
    func skip() { tab.skip() }

    /// The player wants to go somewhere else. While the ball has a pack they can't, and that goes on to its end at once.
    func makeWay() -> Bool {
        guard !tab.isBusy else {
            tab.skip()
            return false
        }
        tab.letGo()
        session.clearTrouble()
        return true
    }

    // MARK: Every frame

    /// Nothing moves but the dust in the air.
    var isResting: Bool { tab.isResting }
    var picture: Picture { tab.picture }

    /// The time is when the frame will be on screen.
    func draw(on layer: CAMetalLayer, view: Viewport, at time: CFTimeInterval, homeBar: Float) {
        // After a pause it goes on where it was.
        let dt = min(max(time - last, 0), 0.05)
        last = time
        self.view = view
        // The tabs are away during an opening, and come back a moment after it. The table is laid out for them all the same.
        if view.bottom > homeBar + 1 { tabs = view.bottom }
        if !tab.isOpening, let tabs { self.view.bottom = tabs }
        tab.resize(self.view)
        tab.isCalm = UIAccessibility.isReduceMotionEnabled
        tab.trouble = session.trouble
        if !isFrozen {
            if let (gravity, time) = motion.latest { tab.tilt(gravity: gravity, at: time) }
            tab.step(Float(dt))
            played += dt
            publish()
        }
        guard let drawable = layer.nextDrawable() else { return }
        renderer.draw(tab.picture, view: self.view, into: drawable.texture, present: { $0.present(drawable) })
    }

    /// Tells the screens what has changed, and only that.
    private func publish() {
        if screen != tab.screen { screen = tab.screen }
        balance.settle(at: played)
        if pops != balance.pops { pops = balance.pops }
        let shown = balance.shown(at: played)
        if coins?.amount != shown?.amount || coins?.gain != shown?.gain { coins = shown }
    }
}

/// Hands pictures to the renderer. Returns those that couldn't be had: the game goes on without them.
@concurrent private func load(_ arts: Set<Art>, from pictures: Pictures, into textures: Textures) async -> Set<Art> {
    await withTaskGroup(of: Art?.self) { group in
        for art in arts {
            guard let path = art.path, !textures.has(art) else { continue }
            group.addTask {
                do {
                    try textures.keep(await pictures.file(path), as: art)
                    return nil
                } catch { return art }
            }
        }
        return await group.reduce(into: []) { missing, art in if let art { missing.insert(art) } }
    }
}
