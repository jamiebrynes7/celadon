import Drawing
import Foundation
import simd

/// The table with the packs there are to open, face up, and the ball that opens them (web/src/home/home-phase.ts).
final class HomePhase: TabPhase {
    /// More than this can't be told apart, so the number says the rest.
    private static let mostInPile = 3
    /// How far from its place the table waits, and from where it is out of view, in widths or heights of the screen: below during
    /// an opening, on the left while the store is there, and on the right while the collection is.
    private static let away: Float = 1.8, hidden: Float = 1.6
    private static let below: SIMD2<Float> = [0, -away], left: SIMD2<Float> = [-away, 0], right: SIMD2<Float> = [away, 0]
    /// How thick a pack is that lies on others, in its own size.
    private static let thick: Float = 1.25
    /// What is drawn over what. All of it lies below the pack of an opening, whose order is 0.
    private enum Order { static let pile = -60, torn = -30, veil = -20, taken = -10 }

    /// The packs of a set, without the one in the player's hand. top has the ones that can be seen, from the bottom up.
    private struct Pile { var set: SetInfo, packs: [WaitingPack], top: [ShelfPack] }
    private struct Taken { var choice: Session.Choice, shelf: ShelfPack }
    /// What the finger does: it carries a pack, or it may still scroll the row or take a pack out of it.
    private enum Hold { case carry(grip: SIMD2<Float>, size: Float), undecided(from: SIMD2<Float>), scroll }

    private let world: World
    /// The player has taken a pack, or wants to open one.
    private let onTake: () -> Void, onChoose: (Session.Choice) -> Void

    private var info: HomeInfo?, missing: Set<Art> = []
    private var layout: HomeLayout, view: Viewport
    /// Along the packs, if they don't all fit.
    private var scroll = Scroll()
    /// The last press stopped a scroll, so it didn't mean a pack.
    private var stopped = false
    private var hold: Hold?
    /// What went wrong, in words.
    var trouble: String?
    private var piles: [Pile] = []
    /// From the front to the back.
    private var torn: [ShelfPack] = []
    /// The pack in the player's hand or in the ball.
    private var taken: Taken?
    private let catcher: Catcher
    /// Where it waits, or nil while it is the player's.
    private var away: SIMD2<Float>? = HomePhase.below
    private var isAway: Bool { away != nil }
    /// Where the table is.
    private var root: Pose

    init(world: World, onTake: @escaping () -> Void, onChoose: @escaping (Session.Choice) -> Void) {
        self.world = world
        self.onTake = onTake
        self.onChoose = onChoose
        view = world.view
        layout = HomeLayout(view, piles: 0, hasHalfOpen: false)
        catcher = Catcher(world: world, layout: layout)
        root = Pose(position: [0, -world.view.h * HomePhase.away, 0])
    }

    /// The ball has a pack, so what the server says about home is about to change.
    var isBusy: Bool { catcher.isCatching }

    /// The player has a pack in their hand, or the ball has one.
    var isHeld: Bool { taken != nil }

    /// The player doesn't want to wait for what the ball does.
    func skip() { catcher.skip() }

    // MARK: What there is

    /// The opening is over. show must follow, with what there is now.
    func enter() {
        away = nil
        world.tint = Colours.neutral
        world.calm()
    }

    /// The tabs are side by side, so it goes to the side that is away from the one that comes. A table that is out of view already
    /// waits there for its return.
    func leave(for tab: Tabs.Kind) {
        putBack()
        away = tab == .collection ? HomePhase.right : HomePhase.left
        if !isVisible { root.position = target }
    }

    /// Where the table is going.
    private var target: SIMD3<Float> { away.map { [$0.x * view.w, $0.y * view.h, 0] } ?? .zero }
    private var isVisible: Bool { abs(root.position.x) < HomePhase.hidden * view.w && abs(root.position.y) < HomePhase.hidden * view.h }

    /// missing has the pictures that couldn't be had, for which there are stand-ins.
    func show(_ now: Known, without missing: Set<Art>) {
        let info = now.home, known = self.info?.waiting
        self.info = info
        self.missing = missing
        // New packs come flying, but those that were there while the player was away lie there already.
        let arrivals = known != nil || isHome ? info.waiting.filter { new in known?.contains { $0.id == new.id } != true } : []
        refresh(Set(arrivals.map(\.id)))
        if known != nil, let latest = arrivals.last { reveal(.pile(latest.set.id)) }
    }

    private var isHome: Bool { length(root.position) < 1 }

    private var halfOpen: [HalfOpenPack] { (info?.halfOpen ?? []).filter { $0.id != taken?.choice.pack } }

    /// Puts out as many packs as there are. The new ones among them fly onto their piles.
    private func refresh(_ arrivals: Set<Int> = []) {
        guard let info else { return }
        let before = piles
        // The pile of the pack in the player's hand stays, so that nothing moves under it.
        piles = SetPile.of(info.waiting, lanes: info.store.lanes).map { pile in
            Pile(set: pile.set, packs: pile.packs.filter { $0.id != taken?.choice.pack }, top: before.first { $0.set.id == pile.set.id }?.top ?? [])
        }
        layOut()
        for i in piles.indices { stack(i, arrivals) }

        let front = Array(halfOpen.prefix(HomeLayout.mostTorn)), lying = torn
        torn = front.map { o in
            let art = PackArt(o.set, o.wrapper, without: missing), there = lying.first { $0.id == o.id }, shelf = there ?? ShelfPack(id: o.id, art: art)
            shelf.art = art
            shelf.showProgress(cards: o.cards, seen: o.seen, cardBack: .of(o.cardBack, without: missing, or: .plainBack))
            return shelf
        }
        layOut()
        for (i, shelf) in torn.enumerated() {
            shelf.order = Order.torn - i
            aimTorn(i)
            if !lying.contains(where: { $0 === shelf }) { shelf.snap() }
        }
    }

    /// Puts out the packs of a pile. Those among the arrivals fly onto it.
    private func stack(_ i: Int, _ arrivals: Set<Int>) {
        let lying = piles[i].top
        piles[i].top = piles[i].packs.suffix(HomePhase.mostInPile).map { p in
            let art = PackArt(p.set, p.wrapper, without: missing), shelf = lying.first { $0.id == p.id } ?? ShelfPack(id: p.id, art: art)
            shelf.art = art
            return shelf
        }
        for (j, shelf) in piles[i].top.enumerated() {
            shelf.order = Order.pile + j
            guard !lying.contains(where: { $0 === shelf }) else { continue }
            // Otherwise it was there already, below the ones that could be seen.
            aimPile(i, j, out: arrivals.contains(shelf.id) ? layout.exit : .zero)
            shelf.snap()
        }
    }

    // MARK: Taking packs and giving them to the ball

    private func isOn(_ at: SIMD2<Float>, _ place: HomeLayout.Place, _ dx: Float = 0) -> Bool {
        abs(at.x - place.x - dx) < Size.packW * place.s / 2 + 0.3 && abs(at.y - place.y) < Size.packH * place.s / 2 + 0.4
    }

    /// What is under a point.
    private func find(_ at: SIMD2<Float>) -> Page.Button.Target? {
        if let i = piles.indices.first(where: { !piles[$0].top.isEmpty && isOn(at, layout.piles[$0]) }) { return .pile(piles[i].set.id) }
        return torn.indices.first { isOn(at, layout.halfOpen, fan($0)) }.map { .halfOpen(torn[$0].id) }
    }

    private var canTake: Bool { !isAway && taken == nil && info != nil && isHome }

    /// Takes the pack on top of a pile, or a half-open one.
    private func take(_ target: Page.Button.Target?) -> Taken? {
        guard canTake else { return nil }
        let new: Taken
        switch target {
        case let .pile(set):
            guard let i = piles.firstIndex(where: { $0.set.id == set }), let shelf = piles[i].top.popLast() else { return nil }
            new = Taken(choice: .waiting(shelf.id), shelf: shelf)
        case let .halfOpen(id):
            guard let i = torn.firstIndex(where: { $0.id == id }) else { return nil }
            new = Taken(choice: .halfOpen(id), shelf: torn.remove(at: i))
        default: return nil
        }
        taken = new
        new.shelf.hasBack = true
        new.shelf.order = Order.taken
        onTake()
        refresh()
        return new
    }

    /// The ball gets the pack.
    private func place(_ new: Taken?) {
        guard let new else { return }
        catcher.take(new.shelf)
        onChoose(new.choice)
    }

    /// The finger lets go of whatever it has. A pack glides back to where it was, if it is still there.
    func putBack() {
        hold = nil
        scroll.release()
        guard let back = taken else { return }
        catcher.letGo(back.shelf)
        taken = nil
        back.shelf.rate = 9
        switch back.choice {
        case let .waiting(id):
            if let set = info?.waiting.first(where: { $0.id == id })?.set.id, let i = piles.firstIndex(where: { $0.set.id == set }) { piles[i].top.append(back.shelf) }
        case .halfOpen: torn.insert(back.shelf, at: 0)
        }
        refresh()
    }

    /// Presses one of the page's buttons.
    func press(_ target: Page.Button.Target) { if isBusy { skip() } else { place(take(target)) } }

    /// Scrolls to a pile or the half-open packs.
    func reveal(_ target: Page.Button.Target) {
        guard layout.overflow > 0 else { return }
        switch target {
        case let .pile(set): if let i = piles.firstIndex(where: { $0.set.id == set }) { scroll.go(to: scroll.x + layout.piles[i].x) }
        case .halfOpen: scroll.go(to: scroll.x + layout.halfOpen.x)
        default: break
        }
    }

    // MARK: The finger

    /// Returns whether the finger has something to hold. Otherwise it tilts everything.
    func down(_ at: SIMD2<Float>) -> Bool {
        stopped = false
        guard layout.overflow > 0, canTake else {
            if let new = take(find(at)) { carry(new, at) }
            return hold != nil
        }
        guard let row = layout.piles.first, abs(at.y - row.y) <= Size.packH * row.s / 2 + 0.4 else { return false }
        stopped = abs(scroll.speed) > 2
        scroll.grab()
        hold = .undecided(from: at)
        return true
    }

    /// dx and dy are how far the finger has moved, in points.
    func move(_ at: SIMD2<Float>, dx: Float, dy: Float) {
        if case let .undecided(from) = hold {
            guard hypot(dx, dy) >= 10 else { return }
            // Upwards takes a pack, and sideways scrolls.
            if -dy > abs(dx) * 0.8, let new = take(find(from)) {
                scroll.release()
                carry(new, from)
            } else { hold = .scroll }
        }
        switch hold {
        case let .carry(grip, size): follow(at + grip, size: size)
        case .scroll: scroll.drag(dx / view.points)
        case .undecided, nil: break
        }
    }

    func up(isCancelled: Bool) {
        let was = hold
        hold = nil
        switch was {
        case .carry: if !isCancelled, catcher.takes { place(taken) } else { putBack() }
        case .scroll, .undecided: scroll.release()
        case nil: break
        }
    }

    func tap(_ at: SIMD2<Float>) {
        if isBusy { return skip() }
        if !stopped { place(take(find(at))) }
    }

    private func carry(_ new: Taken, _ at: SIMD2<Float>) {
        let p = new.shelf.pose.position, grip = SIMD2(p.x, p.y) - at, size = new.shelf.pose.scale
        new.shelf.rate = 22
        hold = .carry(grip: grip, size: size)
        follow(at + grip, size: size)
    }

    /// The pack follows the finger, and the ball takes it if it's let go there.
    private func follow(_ p: SIMD2<Float>, size: Float) {
        guard let shelf = taken?.shelf else { return }
        catcher.near = catcher.nearness(p.x, p.y)
        let behind = p - SIMD2(shelf.pose.position.x, shelf.pose.position.y)
        // It swings behind the finger.
        shelf.to = Pose(
            position: [p.x, p.y, Catcher.held],
            rotation: [clamp(behind.y * -0.12, -0.5, 0.5), clamp(behind.x * 0.16, -0.6, 0.6), clamp(behind.x * -0.06, -0.3, 0.3)],
            scale: size + (layout.ball.s - size) * max(0.35, catcher.near)
        )
    }

    // MARK: The ball

    /// The server opened the pack in the ball.
    func answer() { catcher.answer() }
    /// The server didn't open it.
    func refuse() { catcher.refuse() }
    /// The ball has burst open, and the opening can start.
    var isCaught: Bool { catcher.isOver }

    /// Hands over the pack in the ball, and clears everything else away.
    func handOver() -> ShelfPack? {
        guard let shelf = taken?.shelf else { return nil }
        taken = nil
        catcher.letGo(shelf)
        shelf.shadow = nil
        away = HomePhase.below
        // The light of the burst hides it.
        root.position = target
        // Until show is called again, because the opening changes it.
        info = nil
        piles = []
        torn = []
        return shelf
    }

    // MARK: Where everything lies

    private func fan(_ i: Int) -> Float { (Float(i) - Float(torn.count - 1) / 2) * Size.packW * layout.halfOpen.s * HomeLayout.fan }

    private func layOut() {
        var hasHalfOpen = !torn.isEmpty
        if case .halfOpen = taken?.choice { hasHalfOpen = true }
        let all = HomeLayout(view, piles: piles.count, hasHalfOpen: hasHalfOpen)
        scroll.bound(all.overflow)
        layout = all.scrolled(by: scroll.x)
        catcher.layout = layout
    }

    /// out is how far it is from its place.
    private func aimPile(_ i: Int, _ j: Int, out: SIMD2<Float> = .zero) {
        let place = layout.piles[i], s = place.s, above = Float(piles[i].top.count - 1 - j)
        // Every pack lies a little differently, but always in the same way.
        let seed = sin(Double(j + 1 + i * 5) * 91.7) * 43758.5, tilt = Float(seed - seed.rounded(.down) - 0.5)
        piles[i].top[j].to = Pose(
            position: [place.x + (tilt * 0.35 - above * 0.3 + 0.2) * s + out.x, place.y + (above * 0.34 - 0.3) * s + out.y, Catcher.table + (0.5 + Float(j)) * HomePhase.thick * s],
            rotation: SIMD3(world.lean * 0.25, tilt * 0.11), scale: s
        )
    }

    private func aimTorn(_ i: Int) {
        let place = layout.halfOpen, s = place.s, back = Float(i)
        torn[i].to = Pose(
            position: [place.x + fan(i), place.y + back * 0.5 * s, Catcher.table + (Float(torn.count) - 0.5 - back) * 1.5 * s],
            rotation: SIMD3(world.lean * 0.25, -0.05 - back * 0.07), scale: s * (1 - back * 0.05)
        )
    }

    private var lying: [ShelfPack] { piles.flatMap(\.top) + torn }

    func step(_ dt: Float) {
        // During an opening the tabs are gone, and the light of the burst has to stay where the ball was.
        let lean = world.lean, isNewScreen = !isAway && view != world.view
        if !isAway { view = world.view }
        root.position += (target - root.position) * (world.isCalm ? 1 : ease(7.5, dt))
        // As if the player looked past the packs.
        root.rotation += (SIMD3(lean.x * -0.03, lean.y * -0.05, 0) - root.rotation) * ease(6, dt)
        let before = scroll.x
        scroll.step(dt)
        layOut()
        for i in piles.indices { for j in piles[i].top.indices { aimPile(i, j) } }
        for i in torn.indices { aimTorn(i) }
        let edge = view.w / 2 + Size.packW * layout.piles[0].s
        for shelf in lying {
            // They stay under the finger, and only glide when their places change.
            shelf.shift(x: before - scroll.x)
            if isNewScreen { shelf.snap() } else { shelf.step(dt) }
            shelf.isVisible = abs(shelf.pose.position.x) < edge
            shelf.hasBack = shelf.isTorn
            shelf.shadow = .init(lift: clamp((shelf.pose.position.z - shelf.to.position.z) / Catcher.held, 0, 1))
        }
        catcher.step(dt, taken?.shelf)
        if let shelf = taken?.shelf {
            shelf.step(dt)
            shelf.shadow = .init(lift: clamp((shelf.pose.position.z - Catcher.table) / Catcher.held, 0, 1), dark: catcher.shade)
        }
    }

    /// Whether the ball has let its pack out just now, which puts that back.
    func letsOut() -> Bool {
        guard catcher.isLetOut else { return false }
        putBack()
        return true
    }

    /// Whether nothing moves but what always does.
    var isResting: Bool {
        taken == nil && hold == nil && scroll.isResting && catcher.isResting && distance(root.position, target) < 0.004 && lying.allSatisfy(\.isResting)
    }

    // MARK: What it looks like

    func draw(into p: inout Picture) {
        p.veil = catcher.veil(order: Order.veil)
        guard isVisible else { return }
        let table = root.matrix
        catcher.draw(on: table, into: &p)
        // The table covers it once it's there.
        if length(root.position) < 0.05 { p.backdrop = nil }
        p.packs += (lying + [taken?.shelf].compactMap(\.self)).filter(\.isVisible).map { $0.picture(on: table) }
    }

    private var hint: String {
        if isBusy { return "" }
        if let trouble { return trouble }
        return !halfOpen.isEmpty || piles.contains { !$0.packs.isEmpty } ? "Drag a pack onto the Poké Ball" : ""
    }

    var screen: Tabs.Screen { .table(page) }

    private var page: TablePage {
        var page = TablePage()
        page.hint = hint
        guard !isAway, info != nil else { return page }
        let slid = SIMD2(root.position.x, root.position.y)
        func onScreen(_ x: Float, _ y: Float) -> SIMD2<Float> { view.onScreen(SIMD2(x, y) + slid) }
        func size(_ s: Float) -> SIMD2<Float> { SIMD2(Size.packW, Size.packH) * s * view.points }
        /// VoiceOver passes over what is off the screen, so a button stays at its edge.
        func button(_ id: Page.Button.Target, _ label: String, _ x: Float, _ place: HomeLayout.Place) {
            var at = onScreen(x, place.y)
            at.x = clamp(at.x, 22, view.width - 22)
            page.buttons.append(.init(id: id, label: label, place: at, size: size(place.s)))
        }

        for (pile, place) in zip(piles, layout.piles) where !pile.packs.isEmpty {
            page.piles.append(.init(id: pile.set.id, name: pile.set.name, count: pile.packs.count, place: onScreen(place.x, place.y), size: size(place.s)))
            button(.pile(pile.set.id), "Open a \(pile.set.name) pack. \(pile.packs.count) waiting", place.x, place)
        }
        let halfOpen = halfOpen
        for (i, shelf) in torn.enumerated() {
            guard let o = halfOpen.first(where: { $0.id == shelf.id }) else { continue }
            button(.halfOpen(o.id), "Carry on with the \(o.wrapper.name) pack. \(o.left)", layout.halfOpen.x + fan(i), layout.halfOpen)
        }
        if let first = halfOpen.first {
            let place = layout.halfOpen, below = onScreen(place.x, place.y - Size.packH * place.s * 1.08 / 2) + [0, 14]
            page.halfOpen = .init(words: halfOpen.count > 1 ? "\(halfOpen.count) to finish" : first.left, place: below)
        }
        if piles.isEmpty { page.empty = .init(place: onScreen(layout.piles[0].x, layout.piles[0].y), size: size(layout.piles[0].s)) }
        page.gloom = catcher.gloom > 0.004 ? catcher.gloom : 0
        return page
    }
}

private extension HalfOpenPack {
    /// How far it is, in words.
    var left: String {
        switch cards - seen {
        case cards: "Not opened yet"
        case 0: "All cards seen"
        case 1: "1 card left"
        case let n: "\(n) cards left"
        }
    }
}
