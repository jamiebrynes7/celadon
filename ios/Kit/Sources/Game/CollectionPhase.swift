import Drawing
import Foundation
import simd

/// The collection: a shelf with a binder per set, and one of them open (web/src/collection/collection-phase.ts).
final class CollectionPhase: TabPhase {
    /// The colour of a binder that can't be opened.
    private static let grey: UInt32 = 0x7D858C
    /// Seconds from the shelf to the open pages, and back, and until the open binder says how many cards it has.
    private static let opening: Float = 1.75, closing: Float = 1.35, counted: Float = 1.4
    /// How far away the shelf waits, in widths of the screen. Its edge is out of view earlier, once hidden of the way back is left.
    private static let away: Float = 1.8, hidden: Float = 0.1
    /// How far the bookcase moves back while a binder is open, in world units.
    private static let recede: Float = 9
    /// How far above a binder its count is, in the binder's own size.
    private static let over: Float = 0.75
    /// Points that a finger has to go to turn a page, or a tap would lift it, and how far it may miss an arrow.
    private static let slack: Float = 8, reach: Float = 24

    /// A binder, as the server and the list of sets to come describe it.
    private struct Volume {
        let set: SetInfo
        /// What the server says of it. It's missing for a set that it doesn't have.
        var shelved: ShelvedSet?
        /// The path of the set's icon.
        var symbol: String?

        var canOpen: Bool { shelved?.canOpen ?? false }
        var colour: UInt32 { canOpen ? Colours.parse(shelved?.colour ?? "") : CollectionPhase.grey }
        var spine: Art { .spine(name: set.name, symbol: symbol, isOn: canOpen) }
        var cover: Art? { canOpen ? .cover(name: set.name, logo: shelved?.logo, symbol: symbol) : nil }
        /// How full it is, if it can be opened.
        var tally: Tally? { canOpen ? shelved.map { Tally(owned: $0.owned, cards: $0.cards) } : nil }
        var isComplete: Bool { tally?.isComplete ?? false }
        var art: [Art] { [spine, cover].compactMap(\.self) }
    }

    /// A binder on the shelf.
    private final class Spot {
        var volume: Volume
        /// How far it rocks to one side, after a tap on a binder that stays.
        var rock = Spring(freq: 13, damp: 0.16)
        /// How large its tick is.
        var tick: Float = 0

        init(_ volume: Volume) { self.volume = volume }

        var set: SetInfo { volume.set }
    }

    /// The binder that is off the shelf.
    private final class Open {
        let spot: Spot, pages: BinderPages
        var info: BinderInfo
        /// From 0, on the shelf, to 1, open.
        var t: Float, isClosing = false
        /// How strongly the arrows show. They are faint if there is no page to turn to.
        var arrows: [Float] = [0, 0]

        init(_ spot: Spot, _ info: BinderInfo, _ pages: BinderPages, t: Float) {
            self.spot = spot
            self.info = info
            self.pages = pages
            self.t = t
        }

        var opened: Float { clamp((t - 0.52) / 0.48, 0, 1) }
        /// The pockets on the page that shows.
        var showing: Range<Int> { BinderPages.pockets(of: pages.turning.turned, in: info) }
    }

    private let world: World, gallery: Gallery
    private let onTell: (String) -> Void
    private var lastPages: LastPages

    private var shelf: Shelf?, spots: [Spot] = []
    private var open: Open?
    private var held: HeldCard?
    /// Cards on their way back into their pockets.
    private var returning: [HeldCard] = []
    /// Counts the cards that were asked for, because one is only there once its picture is.
    private var asked = 0
    private var shelfLayout: ShelfLayout, binderLayout: BinderLayout
    private var isAway = true
    /// 0 is off the screen, 1 is here.
    private var shown: Float = 0
    /// How everything is turned, and how much the binder leans along with the phone. It lies still behind a card that is held up, or
    /// it would come through the veil.
    private var turn = SIMD2<Float>(), sway: Float = 1
    private var veil: Float = 0

    init(world: World, gallery: Gallery, lastPages: LastPages, onTell: @escaping (String) -> Void) {
        self.world = world
        self.gallery = gallery
        self.lastPages = lastPages
        self.onTell = onTell
        shelfLayout = ShelfLayout(world.view, count: 1)
        binderLayout = BinderLayout(world.view)
    }

    // MARK: What there is

    func enter() { isAway = false }

    func leave(for _: Tabs.Kind) {
        putBack()
        isAway = true
    }

    /// Shows what there is now. An open binder stays open, and only the pages that changed are painted anew.
    func show(_ known: Known, without _: Set<Art>) {
        guard let shelf = known.shelf else { return }
        self.shelf = shelf
        let before = shelfArt, volumes = CollectionPhase.volumes(of: shelf)
        if volumes.map(\.set) != spots.map(\.set) {
            shut()
            spots = volumes.map(Spot.init)
            layOut()
        }
        for (spot, volume) in zip(spots, volumes) { spot.volume = volume }
        gallery.forget(before.subtracting(shelfArt))
        if let open, let info = shelf.binders[open.spot.set.id] {
            open.info = info
            open.pages.update(info)
        }
    }

    /// The cards that are out of their pockets.
    private var out: [HeldCard] { returning + [held].compactMap(\.self) }

    private var shelfArt: Set<Art> { Set(spots.flatMap(\.volume.art)) }

    /// Every picture that it has.
    var art: Set<Art> { shelfArt.union(CollectionPhase.furniture).union(open?.pages.art ?? []).union(out.flatMap(\.art)) }

    /// What is the same for every binder.
    private static let furniture: Set<Art> = [.lining, .arrow, .tick]

    /// The binders on a shelf: first the sets that the server has, then those to come.
    private static func volumes(of shelf: Shelf) -> [Volume] {
        let sets = shelf.collection.sets, symbols = shelf.collection.symbols, own = sets.map { SetInfo(id: $0.id, name: $0.name) }
        return zip(own, sets).map { Volume(set: $0, shelved: $1, symbol: symbols[$0.id]) } + ComingSet.after(own).map { Volume(set: $0, symbol: symbols[$0.id]) }
    }

    /// The pictures of the binders on a shelf.
    static func art(for shelf: Shelf) -> Set<Art> { furniture.union(volumes(of: shelf).flatMap(\.art)) }

    // MARK: Taking a binder off the shelf and putting it back

    private func pick(_ spot: Spot) {
        guard !isAway, open == nil else { return }
        world.feel(.touch)
        guard let info = shelf?.binders[spot.set.id] else {
            spot.rock.v += spot.rock.x > 0 ? -4.2 : 4.2
            if !spot.volume.canOpen { onTell("The \(spot.set.name) binder isn’t ready yet") }
            return
        }
        let page = lastPages.page(of: spot.set.id, count: BinderPages.count(info))
        open = Open(spot, info, BinderPages(info, at: page, world: world, gallery: gallery), t: world.isCalm ? 1 : 0)
    }

    private func close() {
        guard let open, !open.isClosing else { return }
        putBack()
        open.isClosing = true
        // A page in the air would stay behind.
        open.pages.turning.settle()
    }

    /// The binder is back on the shelf.
    private func shut() {
        // Without putting the cards back, because their pockets go too.
        asked += 1
        for card in out { card.remove() }
        returning = []
        held = nil
        open?.pages.close()
        open = nil
    }

    /// The open binder, once the player can do something with it.
    private var ready: Open? { !isAway && open?.isClosing == false && open?.t == 1 ? open : nil }

    private func turn(by: Int) {
        guard let open = ready, held == nil, open.pages.turning.go(to: open.pages.turning.turned + by) else { return }
        if world.isCalm { open.pages.turning.settle() }
        turned(open)
    }

    /// Another page is open now, or will be in a moment.
    private func turned(_ open: Open) {
        let page = open.pages.turning.turned
        lastPages.remember(page, of: open.spot.set.id)
        world.feel(.leaf)
        onTell("Page \(page + 1) of \(open.pages.turning.leaves.count)")
    }

    // MARK: Looking at a card

    private func lookAt(_ pocket: Int) {
        guard let open = ready, held == nil, open.showing.contains(pocket), let owned = open.info.pockets[pocket].owned, !returning.contains(where: { $0.pocket == pocket }) else { return }
        asked += 1
        let turn = asked, info = open.info, art = HeldCard.art(owned, cardBack: info.cardBack)
        gallery.fetch(art) { [self] missing in
            // The player may have turned the page or left since.
            guard turn == asked, let open = ready, held == nil, open.showing.contains(pocket) else { return gallery.forget(HeldCard.art(owned, cardBack: nil)) }
            // A finger may have taken the page since, and would turn it behind the card.
            _ = open.pages.turning.release(isCancelled: true)
            held = HeldCard(info.pockets[pocket], owned, at: pocket, foil: info.foil, cardBack: info.cardBack, without: missing, from: lying(pocket), world: world, gallery: gallery)
            world.tilt.centre()
            world.feel(.touch)
            onTell("\(info.pockets[pocket].name), \(info.pockets[pocket].rarity.rawValue). \(owned.pulls)")
        }
    }

    private func lying(_ pocket: Int) -> HomeLayout.Place { binderLayout.lying(pocket % BinderSize.perPage) }

    /// A page that the finger holds falls back, and a card that is held up goes back into its pocket.
    func putBack() {
        asked += 1
        _ = open?.pages.turning.release(isCancelled: true)
        guard let held else { return }
        self.held = nil
        held.putBack()
        returning.append(held)
    }

    // MARK: The finger

    var turnsFreely: Bool { held != nil }

    /// Returns whether the finger may turn a page. Otherwise it tilts everything.
    func down(_ at: SIMD2<Float>) -> Bool {
        guard let open = ready, held == nil else { return false }
        let height = (at.y - binderLayout.middle.y) / binderLayout.s - binderLayout.raise
        open.pages.turning.grab(clamp(height / (BinderSize.pageH / 2), -1, 1))
        return true
    }

    func move(_: SIMD2<Float>, dx: Float, dy _: Float) {
        guard abs(dx) > CollectionPhase.slack else { return }
        // A card that is still on its way would come up in front of the page that the finger holds.
        asked += 1
        let went = dx - (dx < 0 ? -CollectionPhase.slack : CollectionPhase.slack)
        open?.pages.turning.drag(went / world.view.points / (BinderSize.pageW * binderLayout.s))
    }

    func up(isCancelled: Bool) {
        if let open, open.pages.turning.release(isCancelled: isCancelled) { turned(open) }
    }

    func tap(_ at: SIMD2<Float>) {
        if held != nil { return putBack() }
        guard let open else {
            let s = shelfLayout.s
            if let i = spots.indices.first(where: { abs(at.x - shelfLayout.spines[$0].x) < BinderSize.spine * s / 2 && abs(at.y - shelfLayout.spines[$0].y) < BinderSize.coverH * s / 2 }) { pick(spots[i]) }
            return
        }
        if let i = [0, 1].first(where: { distance(at, binderLayout.arrow($0)) < CollectionPhase.reach / world.view.points }) { return turn(by: i == 0 ? -1 : 1) }
        if let pocket = binderLayout.pocket(under: at) { lookAt(open.pages.turning.turned * BinderSize.perPage + pocket) }
    }

    func press(_ target: Page.Button.Target) {
        switch target {
        case let .spine(set): if let spot = spots.first(where: { $0.set.id == set }) { pick(spot) }
        case .shelf: close()
        case let .pocket(i): lookAt(i)
        case let .turn(by): turn(by: by)
        case .held: putBack()
        default: break
        }
    }

    /// All of it is always in view.
    func reveal(_: Page.Button.Target) {}

    // MARK: Where everything is

    func step(_ dt: Float) {
        let to: Float = isAway ? 0 : 1, isCalm = world.isCalm, isHeld = held != nil
        shown = isCalm ? to : shown + (to - shown) * ease(7.5, dt)
        guard isVisible else { return }
        layOut()
        sway += ((isHeld ? 0 : 1) - sway) * ease(isHeld ? 14 : 4, dt)
        stepOpen(dt)
        turn += ((isHeld ? .zero : world.lean * [-0.04, -0.07]) - turn) * ease(6, dt)
        for spot in spots {
            if spot !== open?.spot { spot.rock.step(dt) }
            let size: Float = spot.volume.isComplete && spot !== open?.spot ? 1 : 0
            spot.tick = isCalm ? size : spot.tick + (size - spot.tick) * ease(14, dt)
        }
        veil += ((isHeld ? 0.86 : 0) - veil) * ease(isHeld ? 7 : 6, dt)
        if let held { _ = held.step(dt, from: lying(held.pocket), near: binderLayout.near) }
        returning.removeAll { card in
            guard card.step(dt, from: lying(card.pocket), near: binderLayout.near) else { return false }
            card.remove()
            return true
        }
    }

    private func layOut() {
        shelfLayout = ShelfLayout(world.view, count: max(1, spots.count))
        binderLayout = BinderLayout(world.view)
    }

    private func stepOpen(_ dt: Float) {
        guard let open else { return }
        open.t = clamp(open.t + (open.isClosing ? -dt / CollectionPhase.closing : dt / CollectionPhase.opening), 0, 1)
        if world.isCalm { open.t = open.isClosing ? 0 : 1 }
        if open.isClosing, open.t == 0 { return shut() }
        let turning = open.pages.turning
        for (i, isOn) in [turning.hasBack, turning.hasMore].enumerated() { open.arrows[i] += ((isOn ? 1 : 0.3) - open.arrows[i]) * ease(8, dt) }
        open.pages.step(dt, cover: Hinges(opened: open.opened).angle)
    }

    private var isVisible: Bool { shown > CollectionPhase.hidden }

    /// Whether nothing moves but what always does, a little.
    var isResting: Bool {
        guard isVisible else { return isAway }
        return shown > 0.999 && held == nil && returning.isEmpty && veil < 0.004 && sway > 0.99 && open.map { $0.t == 1 && !$0.isClosing && $0.pages.isResting } ?? true && spots.allSatisfy { spot in
            spot.rock.isResting && abs(spot.tick - (spot.volume.isComplete && spot !== open?.spot ? 1 : 0)) < 0.01
        }
    }

    /// Where a binder on the shelf is. It rocks on the corner that stays on the board.
    private func standing(_ i: Int) -> Pose {
        let s = shelfLayout.s, at = shelfLayout.spines[i], a = spots[i].rock.x * 0.12, tall = BinderSize.coverH * s / 2, half = BinderSize.spine * s / 2, pivot = a > 0 ? -half : half
        return shelfLayout.standing(at: [at.x + pivot - pivot * cos(a) - tall * sin(a), at.y - tall + cos(a) * tall - pivot * sin(a), min(0.8, abs(a) * 26)], rolled: a)
    }

    /// It is pulled out by its spine, comes closer while it turns to its cover, and opens.
    private func pose(_ open: Open) -> Pose {
        let t = open.t, spine = spots.firstIndex { $0 === open.spot }.map { shelfLayout.spines[$0] } ?? .zero, lean = world.lean * sway
        let pull = smooth(0, 0.3, t), carry = smooth(0.13, 0.62, t), turn = smooth(0.16, 0.66, t), spread = smooth(0.5, 1, t)
        let s = shelfLayout.s * pow(binderLayout.s / shelfLayout.s, carry)
        // The point of the binder that is led along the way: first the middle of the spine, then that of the cover, then the rings.
        let middle = BinderSize.below + BinderSize.board / 2, half = BinderSize.spine / 2
        let led = SIMD3(half - BinderSize.board / 2 + BinderSize.coverW / 2 * turn, 0, half - middle + half * turn) * (1 - spread)
        let rotation = SIMD3(lean.x * 0.12 * carry, (1 - turn) * .pi / 2 + lean.y * 0.16 * carry * (1 - 0.6 * spread), sin(turn * .pi) * -0.07)
        let to = SIMD3(
            spine.x * (1 - carry) + binderLayout.middle.x * spread,
            spine.y + (binderLayout.middle.y - spine.y) * carry + sin(carry * .pi) * 0.5,
            BinderSize.coverW * shelfLayout.s * 0.9 * pull * (1 - carry) + sin(carry * .pi) * 1.5
        )
        return Pose(position: to - led.turned(by: rotation) * s, rotation: rotation, scale: s)
    }

    // MARK: What it looks like

    private var root: Pose { Pose(position: [(shown - 1) * world.view.w * CollectionPhase.away, 0, 0], rotation: [turn.x, turn.y, 0]) }

    func draw(into p: inout Picture) {
        guard isVisible else { return }
        let view = world.view, s = shelfLayout.s, tall = BinderSize.coverH * s, root = root.matrix, near = open.map { smooth(0.1, 0.6, $0.t) } ?? 0
        let behind = root * Pose(position: [0, 0, -CollectionPhase.recede * near]).matrix
        func veil(_ z: Float, _ dark: Float) -> Picture.Collection.Veil { .init(model: root * Pose(position: [0, Viewport.middle, z]).matrix, dark: dark) }
        var collection = Picture.Collection(bookcase: .init(
            model: behind, size: [view.w * 2, view.h * 1.6], boards: shelfLayout.boards, tall: tall, pitch: shelfLayout.pitch
        ))
        for (i, spot) in spots.enumerated() {
            if spot !== open?.spot { collection.binders.append(.init(model: behind * standing(i).matrix, colour: spot.volume.colour, spine: spot.volume.spine, cover: spot.volume.cover)) }
            guard spot.tick > 0.01 else { continue }
            let at = shelfLayout.spines[i]
            collection.ticks.append(behind * Pose(position: [at.x, at.y + (tall + BinderSize.tick * s) / 2, 0.1], scale: spot.tick * s).matrix)
        }
        // Between the bookcase and the binder.
        if near > 0 { collection.shade = veil(1.2 - CollectionPhase.recede * near, 0.6 * near) }
        if let open { collection.binders.append(picture(of: open, on: root)) }
        if self.veil > 0.004 { collection.veil = veil(BinderLayout.veilZ, self.veil) }
        collection.cards = out.map { card in
            var picture = card.picture
            picture.model = root * picture.model
            return picture
        }
        p.collection = collection
        // The bookcase covers it once it's there.
        if shown > 0.995 { p.backdrop = nil }
    }

    private func picture(of open: Open, on root: float4x4) -> Picture.Collection.Binder {
        let spot = open.spot, opened = open.opened, flat = smooth(0.93, 1, opened)
        var binder = Picture.Collection.Binder(model: root * pose(open).matrix, colour: spot.volume.colour, spine: spot.volume.spine, cover: spot.volume.cover, opened: opened)
        binder.raise = binderLayout.raise
        binder.pages = open.pages.picture(without: Set(out.map(\.pocket)))
        binder.foil = Foil.Pattern(named: open.info.foil)
        binder.lean = [world.lean.y, -world.lean.x] * 0.55 * sway
        // They lie on both covers, so they are only there once those lie flat.
        if flat > 0 { binder.arrows = binderLayout.arrows.enumerated().map { .init(place: $1, pointsRight: $0 == 1, shown: flat * open.arrows[$0]) } }
        return binder
    }

    var screen: Tabs.Screen { .collection(page) }

    private var page: CollectionPage {
        var page = CollectionPage()
        page.isThere = shelf != nil
        guard !isAway, shelf != nil else { return page }
        guard let open, !open.isClosing else {
            if open == nil { page.counts = spots.indices.compactMap(count) }
            page.buttons = spots.indices.map(spine)
            return page
        }
        page.canClose = true
        if open.t >= CollectionPhase.counted / CollectionPhase.opening { page.total = .init(owned: open.info.pockets.count { $0.owned != nil }, cards: open.info.pockets.count) }
        guard open === ready else { return page }
        if let held, let owned = open.info.pockets[held.pocket].owned {
            let info = open.info.pockets[held.pocket], words = CollectionPage.Held(
                name: info.name, rarity: info.rarity.rawValue, mark: info.rarity.mark, number: "\(info.number)/\(open.info.pockets.count)", pulls: owned.pulls
            )
            page.held = words
            page.buttons = [heldButton(words)]
        } else { page.buttons = pockets(open) + arrows(open) }
        return page
    }

    private func spine(_ i: Int) -> Page.Button {
        let spot = spots[i], s = shelfLayout.s * world.view.points
        var label = "\(spot.set.name). Coming soon"
        if let tally = spot.volume.tally { label = "Open the \(spot.set.name) binder. \(tally.owned) of \(tally.cards) cards\(spot.volume.isComplete ? ". Complete" : "")" }
        return .init(id: .spine(spot.set.id), label: label, place: world.view.onScreen(shelfLayout.spines[i]), size: SIMD2(BinderSize.spine, BinderSize.coverH) * s, isOn: spot.volume.canOpen)
    }

    /// Goes along with the shelf as that leans. A complete binder has its tick there instead.
    private func count(_ i: Int) -> CollectionPage.Count? {
        let spot = spots[i], s = shelfLayout.s, at = shelfLayout.spines[i], view = world.view
        guard let tally = spot.volume.tally, !tally.isComplete else { return nil }
        let p = root.matrix * SIMD4(at.x, at.y + (BinderSize.coverH / 2 + CollectionPhase.over) * s, 0, 1), grown = view.distance / (view.distance - p.z)
        let place = view.onScreen([p.x * grown, Viewport.middle + (p.y - Viewport.middle) * grown])
        // Less than a pixel isn't worth telling the screen.
        return .init(id: spot.set.id, tally: tally, place: (place * 2).rounded(.toNearestOrEven) / 2, width: shelfLayout.pitch * view.points)
    }

    private func pockets(_ open: Open) -> [Page.Button] {
        let size = SIMD2(Size.cardW, Size.cardH) * binderLayout.s * world.view.points
        return open.showing.map { i in
            let pocket = open.info.pockets[i], place = lying(i), isOn = pocket.owned != nil
            return .init(id: .pocket(i), label: "\(pocket.number), \(pocket.name), \(pocket.rarity.rawValue)\(isOn ? "" : ". Missing")", place: world.view.onScreen([place.x, place.y]), size: size, isOn: isOn)
        }
    }

    /// Both are always there, or VoiceOver would lose its place at the first page and the last.
    private func arrows(_ open: Open) -> [Page.Button] {
        let turning = open.pages.turning
        return [(0, "Previous page", "This is the first one", turning.hasBack), (1, "Next page", "This is the last one", turning.hasMore)].map { i, label, why, isOn in
            .init(id: .turn(i == 0 ? -1 : 1), label: isOn ? label : "\(label). \(why)", place: world.view.onScreen(binderLayout.arrow(i)), size: [44, 44], isOn: isOn)
        }
    }

    /// It covers the card at the distance that it is held.
    private func heldButton(_ words: CollectionPage.Held) -> Page.Button {
        let view = world.view, near = binderLayout.near, grown = view.distance / (view.distance - BinderLayout.nearZ)
        let at = SIMD2(near.x, Viewport.middle + (near.y - Viewport.middle) * grown)
        return .init(
            id: .held, label: "\(words.name), \(words.rarity), \(words.number). \(words.pulls). Put it back",
            place: view.onScreen(at), size: SIMD2(Size.cardW, Size.cardH) * near.s * grown * view.points
        )
    }
}
