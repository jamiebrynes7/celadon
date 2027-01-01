import Drawing
import Foundation
import simd

/// The store: a wall of pegs to walk along, with a pack in front on each (web/src/store/store-phase.ts).
final class StorePhase: TabPhase {
    /// Seconds between a pack that was taken and the next one.
    private static let next: Float = 0.45
    /// How far away the wall waits, in widths of the screen. Its edge is out of view earlier, once hidden of the way back is left.
    private static let away: Float = 1.8, hidden: Float = 0.1
    /// The seconds from when a set arrives: its hanger shakes and drops, and its gift comes in and lands on the peg. It hangs
    /// there until it's taken, and stirs now and then.
    private static let hangerShakes: Float = 0.7, hangerDrops: Float = 1.15, giftComes: Float = 1.55, giftLands: Float = 2.5, stir: Float = 3

    /// A place on the wall.
    private final class Spot {
        /// What hangs on the peg behind the pack in front, or instead of packs if the set is still to come.
        enum Hung { case stock(Stock), hanger(Hanger) }

        let set: SetInfo, peg: Peg
        var on: Hung
        /// The pack in front.
        var front: (wrapper: WrapperInfo, lastPurchase: Int)?
        var shelf: ShelfPack?
        /// How dark the pack still is, which comes to the front.
        var shade: Float = 0
        /// How far the pack swings. Every peg has its own beat.
        var swing: Spring
        /// Seconds until the next pack comes, once one was taken.
        var wait: Float?

        init(_ set: SetInfo, _ peg: Peg, _ on: Hung, freq: Float) {
            self.set = set
            self.peg = peg
            self.on = on
            swing = Spring(freq: freq, damp: 0.13)
        }

        var hanger: Hanger? { if case let .hanger(hanger) = on { hanger } else { nil } }
        var stock: Stock? { if case let .stock(stock) = on { stock } else { nil } }
    }

    /// The pack that the player looks at, off its peg. from is how far it was turned when the finger took hold of it.
    private struct Near { var spot: Spot, yaw = Spring(freq: 7, damp: 0.72), pitch = Spring(freq: 7, damp: 0.72), from: Float? = nil }
    /// Something that dropped off its peg, along the wall.
    private struct Falling {
        enum What { case pack(ShelfPack), hanger(Hanger) }
        var what: What, pose: Pose, v: Float, spin: Float
    }
    /// A set that is unlocked while the player looks on.
    private struct Arrival { var spot: Spot, art: PackArt, time: Float = 0 }

    private let world: World
    /// The player turns to something, so what went wrong before is no longer news.
    private let onTake: () -> Void
    /// The player took a set's gift, or left. false if that was before its hanger dropped, so that the set can arrive again.
    private let onArrived: (_ set: String, _ isSeen: Bool) -> Void
    /// What a player who can't see it has to be told.
    private let onTell: (String) -> Void

    private var info: HomeInfo?, missing: Set<Art> = []
    private var spots: [Spot] = [], falling: [Falling] = []
    private var near: Near?, arrival: Arrival?
    private var layout: StoreLayout, scroll = Scroll(), speed: Float = 0
    private var isAway = true
    /// 0 is off the screen, 1 is here.
    private var shown: Float = 0
    /// How the wall is turned, and how dark it is behind the pack that is near.
    private var turn = SIMD2<Float>(), dark: Float = 0
    /// What went wrong, in words.
    var trouble: String?

    init(world: World, onTake: @escaping () -> Void, onArrived: @escaping (String, Bool) -> Void, onTell: @escaping (String) -> Void) {
        self.world = world
        self.onTake = onTake
        self.onArrived = onArrived
        self.onTell = onTell
        layout = StoreLayout(world.view, count: 1)
    }

    /// The pack that the player looks at. Its purchase is from the same news as what hangs here, not from newer ones.
    var frontPack: FrontPack? {
        guard let spot = near?.spot, let front = spot.front, let info else { return nil }
        return FrontPack(set: spot.set, wrapper: front.wrapper, purchase: info.store.nextPurchase)
    }

    // MARK: What there is

    func enter() { isAway = false }

    func leave() {
        putBack()
        endArrival()
        for spot in spots { if let hanger = spot.hanger, hanger.showsBack { hanger.turn(1) } }
        isAway = true
    }

    func vanish() {
        shown = 0
        dark = 0
        falling = []
        for spot in spots {
            spot.hanger?.settle()
            if let shelf = spot.shelf {
                aimHanging(spot, shelf)
                shelf.snap()
            }
        }
    }

    /// missing has the pictures that couldn't be had, for which there are stand-ins.
    func show(_ info: HomeInfo, without missing: Set<Art>) {
        self.info = info
        self.missing = missing
        hangPegs(info)
        for spot in spots {
            guard let lane = info.store.lanes.first(where: { $0.set.id == spot.set.id }) else { continue }
            let price = TagLabel.price(info.store.coinPrice)
            if let hanger = spot.hanger { openLane(spot, hanger, price) }
            // A gift has no price yet.
            if arrival?.spot !== spot { spot.peg.relabel(price) }
            // Another device took it, or a purchase worked whose answer was lost.
            if spot.shelf != nil, spot.front?.lastPurchase != lane.lastPurchase { drop(spot) }
            if let shelf = spot.shelf, let wrapper = lane.wrapper { shelf.art = PackArt(spot.set, wrapper, without: missing) }
            if spot.shelf == nil { spot.front = lane.wrapper.map { ($0, lane.lastPurchase) } }
        }
    }

    /// The pack is the player's, wherever it is by now.
    func sold(_ pack: FrontPack) {
        // News from the server may have been faster, and then the next pack hangs there.
        guard let spot = spots.first(where: { $0.set.id == pack.set.id }), let front = spot.front, front.lastPurchase < pack.purchase else { return }
        info?.store.nextPurchase = pack.purchase + 1
        world.feel(.got)
        drop(spot)
    }

    /// The signs to draw ahead of time.
    static func signs(for home: HomeInfo) -> Set<Art> {
        let coming = ComingSet.after(home), first = home.store.lanes.count
        var signs = Set(home.store.lanes.map { Art.tag(set: $0.set.name, .price(home.store.coinPrice)) })
        for (i, next) in coming.enumerated() { signs.formUnion(Hanger.art(first + i - 1, next.condition) + [.tag(set: next.set.name, .coming)]) }
        // For when it is unlocked.
        if let next = coming.first { signs.formUnion([.tag(set: next.set.name, .gift), .tag(set: next.set.name, .price(home.store.coinPrice))]) }
        return signs
    }

    /// Every set keeps its peg when it is unlocked, so they are only made anew if the server has one that the app doesn't know.
    private func hangPegs(_ info: HomeInfo) {
        let coming = ComingSet.after(info), sets = info.store.lanes.map(\.set) + coming.map(\.set)
        func condition(_ set: SetInfo) -> ComingSet.Condition? { coming.first { $0.set.id == set.id }?.condition }
        guard sets.map(\.id) != spots.map(\.set.id) else {
            for spot in spots { if let condition = condition(spot.set) { spot.hanger?.condition = condition } }
            return
        }
        putBack()
        endArrival()
        spots = sets.enumerated().map { i, set in
            let condition = condition(set), freq = world.luck.between(4.6, 5.7)
            return Spot(
                set, Peg(set.name, condition == nil ? .price(info.store.coinPrice) : .coming),
                condition.map { .hanger(Hanger(i - 1, $0)) } ?? .stock(Stock(luck: &world.luck)), freq: freq
            )
        }
    }

    // MARK: How a set arrives

    /// The hanger drops off its peg, and packs take its place after these seconds.
    private func openLane(_ spot: Spot, _ hanger: Hanger, _ label: TagLabel, after wait: Float = StorePhase.next) {
        falling.append(.init(what: .hanger(hanger), pose: Pose(position: [x(spot), layout.peg, 0], rotation: hanger.rotation, scale: layout.s), v: 5, spin: side * 0.7))
        spot.on = .stock(Stock(after: wait, luck: &world.luck))
        spot.wait = wait + StorePhase.next
        spot.peg.relabel(label)
    }

    private var side: Float { world.luck.unit() < 0.5 ? 1 : -1 }

    /// Shows how a set arrives: its hanger drops off, and its first pack swings onto the peg. Another one waits until that is over.
    func receive(_ gift: WaitingPack, without missing: Set<Art>) {
        guard arrival == nil else { return }
        guard !isAway else { return onArrived(gift.set.id, false) }
        guard let spot = spots.first(where: { $0.set.id == gift.set.id }), spot.hanger != nil else { return onArrived(gift.set.id, true) }
        putBack()
        arrival = Arrival(spot: spot, art: PackArt(gift.set, gift.wrapper, without: missing))
    }

    private func endArrival() {
        guard let arrival else { return }
        let spot = arrival.spot
        self.arrival = nil
        if spot.stock != nil, let info { spot.peg.relabel(.price(info.store.coinPrice)) }
        if spot.shelf != nil { drop(spot) }
        onArrived(spot.set.id, arrival.time >= StorePhase.hangerDrops)
    }

    private func stepArrival(_ dt: Float) {
        guard let arrival else { return }
        let spot = arrival.spot, before = arrival.time, isCalm = world.isCalm
        // The store slides in first, and walks up to the peg.
        if before == 0 { scroll.go(to: x(spot)) }
        guard shown >= 0.98 else { return }
        let now = before + (isCalm ? StorePhase.giftLands + dt : dt)
        self.arrival?.time = now
        func passes(_ at: Float) -> Bool { before < at && now >= at }
        func push(_ v: Float) { if !isCalm { spot.swing.v += v } }
        if passes(StorePhase.hangerShakes) {
            push(1.5)
            world.feel(.touch)
        }
        if passes(StorePhase.hangerDrops), let hanger = spot.hanger {
            openLane(spot, hanger, .gift, after: isCalm ? 0 : StorePhase.giftLands - StorePhase.hangerDrops)
            let banner = StorePhase.banner(spot.set)
            onTell("\(banner.title) \(banner.words)")
        }
        if passes(StorePhase.giftComes) {
            let shelf = ShelfPack(id: 0, art: arrival.art)
            spot.shelf = shelf
            aimHanging(spot, shelf)
            shelf.snap()
        }
        if passes(StorePhase.giftLands), let shelf = spot.shelf {
            shelf.rate = 24
            push(1.7)
            world.feel(.got)
        }
        if now > StorePhase.giftLands + StorePhase.stir, floor(now / StorePhase.stir) > floor(before / StorePhase.stir) { push(0.9) }
    }

    private static func banner(_ set: SetInfo) -> StorePage.Banner { .init(title: "\(set.name) set unlocked!", words: "Have a gift pack on the house!") }

    /// Whether the gift hangs on this peg, for the player to take.
    private func isGift(_ spot: Spot) -> Bool { arrival.map { $0.spot === spot && $0.time >= StorePhase.giftLands } ?? false }

    private func takeGift() {
        world.feel(.got)
        endArrival()
    }

    /// Brings the gift down from above, as if in a hand, and back over the tip of its peg. part goes from 0 to 1.
    private func carryIn(_ shelf: ShelfPack, _ part: Float) {
        let s = layout.s, left = pow(1 - part, 2.4)
        shelf.to.position += [left * 5 * s, left * (world.view.h * 0.75) + smooth(0, 0.25, 1 - part) * 0.5 * s, smooth(0, 0.4, 1 - part) * 3.4 * s]
        shelf.to.rotation += [0, left * 0.9, -left * 0.5]
        shelf.snap()
    }

    // MARK: Taking packs off their pegs and putting them back

    func press(_ target: Page.Button.Target) {
        switch target {
        case .near: putBack()
        case let .peg(set):
            guard !isAway, near == nil, let spot = spots.first(where: { $0.set.id == set }) else { return }
            if isGift(spot) {
                takeGift()
                onTell("The \(spot.set.name) pack is under Packs")
            } else if let hanger = spot.hanger { turnHanger(spot, hanger, 1) } else { lookAt(spot) }
        default: break
        }
    }

    /// Scrolls to a peg.
    func reveal(_ target: Page.Button.Target) {
        if case let .peg(set) = target, near == nil, let spot = spots.first(where: { $0.set.id == set }) { scroll.go(to: x(spot)) }
    }

    private func turnHanger(_ spot: Spot, _ hanger: Hanger, _ direction: Float) {
        world.feel(.touch)
        hanger.turn(direction)
        spot.swing.v += 0.3 * direction
    }

    private func lookAt(_ spot: Spot) {
        guard let shelf = spot.shelf, spot.front != nil, near == nil, !isAway else { return }
        onTake()
        // Turned as it hangs, so that it doesn't jump.
        var near = Near(spot: spot)
        near.yaw.x = shelf.pose.rotation.y
        near.pitch.x = shelf.pose.rotation.x
        near.yaw.v = 2.2
        self.near = near
        shelf.rate = 7
        world.feel(.touch)
    }

    func putBack() {
        scroll.release()
        guard let spot = near?.spot else { return }
        near = nil
        spot.shelf?.rate = 7
        spot.swing.v += 0.5
        onTake()
    }

    /// The pack in front leaves the store, and makes room for the next.
    private func drop(_ spot: Spot) {
        if near?.spot === spot { near = nil }
        if let shelf = spot.shelf { falling.append(.init(what: .pack(shelf), pose: shelf.pose, v: 7, spin: world.luck.between(-0.45, 0.45))) }
        spot.shade = 0
        spot.shelf = nil
        spot.front = nil
        spot.wait = StorePhase.next
    }

    /// The next pack comes forward out of the shade. The first ones hang there already.
    private func bringNext(_ spot: Spot) {
        guard let front = spot.front else { return }
        let shelf = ShelfPack(id: front.lastPurchase, art: PackArt(spot.set, front.wrapper, without: missing))
        spot.shelf = shelf
        aimHanging(spot, shelf)
        shelf.snap()
        if spot.wait == nil { spot.swing.v += world.luck.between(-0.175, 0.175) } else {
            shelf.pose.position.z = -Stock.step * layout.s
            shelf.rate = 4.5
            spot.shade = 1
            spot.stock?.moveUp()
            spot.swing.v += side * 0.6
        }
        spot.wait = nil
    }

    // MARK: The finger

    func down(_: SIMD2<Float>) -> Bool {
        if trouble != nil { onTake() }
        if let yaw = near?.yaw { near?.from = yaw.x } else { scroll.grab() }
        return true
    }

    func move(_: SIMD2<Float>, dx: Float, dy: Float) {
        // The pack follows the finger round.
        guard let from = near?.from else { return scroll.drag(dx / world.view.points) }
        near?.yaw.to = from + dx * 0.0115
        near?.pitch.to = clamp(dy * 0.006, -0.7, 0.7)
    }

    func up(isCancelled _: Bool) {
        scroll.release()
        guard let held = near, held.from != nil else { return }
        // It comes to rest on its front or its back.
        near?.from = nil
        near?.yaw.to = ((held.yaw.x + held.yaw.v * 0.16) / .pi).rounded() * .pi
        near?.pitch.to = 0
    }

    func tap(_ at: SIMD2<Float>) {
        if near != nil { return putBack() }
        let s = layout.s, along = at.x + scroll.x
        guard !isAway, at.y < layout.peg + StoreLayout.tagRoom * s, at.y > layout.peg - Size.packH * s - 0.2,
              let spot = spots.first(where: { abs(along - x($0)) < layout.pitch / 2 }) else { return }
        if isGift(spot) { return takeGift() }
        if let hanger = spot.hanger { turnHanger(spot, hanger, along < x(spot) ? 1 : -1) } else { lookAt(spot) }
    }

    // MARK: Where everything is

    /// How far a peg is along the wall.
    private func x(_ spot: Spot) -> Float { Float(spots.firstIndex { $0 === spot } ?? 0) * layout.pitch }

    private func aimHanging(_ spot: Spot, _ shelf: ShelfPack) {
        let x = x(spot)
        shelf.to = layout.hanging(at: x, swing: spot.swing.x, turn: sin(world.time * 0.7 + x) * 0.02)
    }

    private func stepNear(_ dt: Float) {
        guard var near, let shelf = near.spot.shelf else { return }
        let time = world.time
        shelf.to = layout.nearPose(at: scroll.x, rotation: shelf.to.rotation)
        shelf.to.position.y += sin(time * 1.3) * 0.06
        shelf.rate += (11 - shelf.rate) * ease(3, dt)
        shelf.step(dt)
        // While it's held, the finger alone turns it.
        let lean = near.from == nil ? world.lean * 0.5 : .zero
        shelf.pose.rotation = [near.pitch.step(dt) + lean.x, near.yaw.step(dt) + lean.y + sin(time * 0.9) * 0.03, sin(time * 0.7) * 0.012]
        self.near = near
    }

    private func step(_ spot: Spot, _ dt: Float, push: Float) {
        spot.swing.v += push
        spot.swing.step(dt)
        if spot.shelf == nil {
            if let wait = spot.wait { spot.wait = max(0, wait - dt) }
            if (spot.wait ?? 0) == 0 { bringNext(spot) }
        }
        let isNear = near?.spot === spot
        if let shelf = spot.shelf, !isNear {
            aimHanging(spot, shelf)
            if let arrival, arrival.spot === spot, arrival.time < StorePhase.giftLands {
                carryIn(shelf, (arrival.time - StorePhase.giftComes) / (StorePhase.giftLands - StorePhase.giftComes))
            }
            shelf.rate += (24 - shelf.rate) * ease(1.6, dt)
            shelf.step(dt)
        }
        spot.shade *= 1 - ease(5, dt)
        if spot.shade < 0.01 { spot.shade = 0 }
        switch spot.on {
        case let .stock(stock): stock.step(dt, swing: spot.swing.x)
        case let .hanger(hanger): hanger.step(dt, swing: spot.swing.x)
        }
        spot.peg.step(dt, swing: spot.swing.x, isNear: isNear, isBare: spot.stock.map { !$0.isThere } ?? false)
    }

    func step(_ dt: Float) {
        let to: Float = isAway ? 0 : 1, view = world.view
        shown = world.isCalm ? to : shown + (to - shown) * ease(7.5, dt)
        guard isVisible else { return }

        let size = layout.s
        layout = StoreLayout(view, count: spots.count)
        scroll.bound(layout.length, step: layout.pitch)
        scroll.step(dt)
        // What hangs lags behind when the wall speeds up.
        let push = clamp((scroll.speed - speed) * 0.05, -0.5, 0.5)
        speed = scroll.speed
        stepArrival(dt)
        if size != layout.s { for spot in spots { spot.shelf?.rate = 24 } }
        // It turns a little around the middle, as if the player looked past the packs.
        turn += ((near == nil ? world.lean * [-0.04, -0.07] : .zero) - turn) * ease(6, dt)
        for spot in spots { step(spot, dt, push: push) }
        stepNear(dt)
        for i in falling.indices {
            falling[i].v -= 62 * dt
            falling[i].pose.position.y += falling[i].v * dt
            falling[i].pose.rotation += [0.5 * dt, 0, falling[i].spin * dt]
        }
        falling.removeAll { $0.pose.position.y < -view.h }
        dark += ((near == nil ? 0 : StoreLayout.nearDark) - dark) * ease(near == nil ? 5 : 7, dt)
    }

    private var isVisible: Bool { shown > StorePhase.hidden }

    /// Whether nothing moves but what always does, a little.
    var isResting: Bool {
        guard isVisible else { return isAway }
        return shown > 0.999 && near == nil && arrival.map { $0.time > StorePhase.giftLands + 1 } ?? true && falling.isEmpty && scroll.isResting && dark < 0.004 && spots.allSatisfy { spot in
            (spot.shelf?.isResting ?? (spot.front == nil)) && spot.shade == 0 && abs(spot.swing.v) < 0.03 && spot.peg.isResting && (spot.stock?.isResting ?? true) && (spot.hanger?.isResting ?? true)
        }
    }

    // MARK: What it looks like

    func draw(into p: inout Picture) {
        guard isVisible else { return }
        let view = world.view, s = layout.s
        let root = Pose(position: [(1 - shown) * view.w * StorePhase.away, 0, 0], rotation: [turn.x, turn.y, 0]).matrix, rack = root * Pose(position: [-scroll.x, 0, 0]).matrix
        var store = Picture.Store(wall: layout.wall(view, on: root, scroll: scroll.x))
        store.dark = dark > 0.004 ? dark : 0
        let edge = view.w / 2 + Size.packW * s
        for spot in spots {
            let x = x(spot), isNear = near?.spot === spot, isSeen = abs(x - scroll.x) < edge
            // Packs are the dearest thing to draw, so only those on the screen are.
            if let shelf = spot.shelf, isSeen || isNear {
                // From in front, its back can't be seen.
                shelf.hasBack = isNear || cos(shelf.pose.rotation.y) < 0.9
                let pack = shelf.picture(on: rack)
                store.packs.append(pack)
                if spot.shade > 0 { store.shades.append(Stock.shade(over: pack, spot.shade)) }
            }
            guard isSeen else { continue }
            let peg = rack * Pose(position: [x, layout.peg, 0], scale: s).matrix
            store.pegs.append(spot.peg.picture(peg))
            switch spot.on {
            case let .stock(stock): store.stock += stock.picture(on: peg)
            case let .hanger(hanger): store.hangers.append(hanger.picture(peg * Pose(rotation: hanger.rotation).matrix))
            }
        }
        for fallen in falling {
            switch fallen.what {
            case let .pack(shelf):
                shelf.pose = fallen.pose
                shelf.hasBack = true
                store.packs.append(shelf.picture(on: rack))
            case let .hanger(hanger): store.hangers.append(hanger.picture(rack * fallen.pose.matrix))
            }
        }
        p.store = store
        // The wall covers it once it's there.
        if shown > 0.995 { p.backdrop = nil }
    }

    var screen: Tabs.Screen { .store(page) }

    private var page: StorePage {
        var page = StorePage()
        guard !isAway, let info else { return page }
        page.hint = trouble ?? (near == nil ? "" : "Tap to put it back")
        // Other words come first.
        if let arrival, page.hint.isEmpty, arrival.time >= StorePhase.hangerDrops { page.banner = StorePhase.banner(arrival.spot.set) }
        let view = world.view
        if near != nil {
            page.offer = .init(price: info.store.coinPrice, takesTicket: info.canAfford(.ticket), takesCoins: info.canAfford(.coins))
            // It covers the pack at the distance that it is held.
            let place = layout.near, grown = view.distance / (view.distance - StoreLayout.nearZ), at = SIMD2(place.x, Viewport.middle + (place.y - Viewport.middle) * grown)
            page.buttons = [.init(id: .near, label: "Put it back", place: view.onScreen(at), size: SIMD2(Size.packW, Size.packH) * place.s * grown * view.points)]
            return page
        }
        let slid = (1 - shown) * view.w * StorePhase.away
        for spot in spots {
            guard let label = label(spot, info) else { continue }
            var at = view.onScreen([x(spot) - scroll.x + slid, layout.peg - Size.packH * layout.s / 2])
            // VoiceOver passes over what is off the screen, so a button stays at its edge.
            at.x = clamp(at.x, 22, view.width - 22)
            page.buttons.append(.init(id: .peg(spot.set.id), label: label, place: at, size: SIMD2(Size.packW, Size.packH) * layout.s * view.points))
        }
        return page
    }

    /// What to say of what hangs on a peg. An empty one has nothing to press.
    private func label(_ spot: Spot, _ info: HomeInfo) -> String? {
        // What its back says too, because turning it over tells nobody who can't see it anything.
        if let hanger = spot.hanger { return "\(spot.set.name), coming soon. \(hanger.condition.words). Turn it over" }
        if arrival?.spot === spot { return isGift(spot) ? "Take the \(spot.set.name) gift pack" : nil }
        guard let front = spot.front, spot.shelf != nil else { return nil }
        return "Look at the \(spot.set.name) pack with \(front.wrapper.name). 1 ticket or \(info.store.coinPrice) coins"
    }
}
