import Drawing
import simd

/// All cards of the pack side by side (web/src/opening/summary-phase.ts).
final class SummaryPhase {
    private static let gap: Float = 0.35
    /// How bright a duplicate is, and a new card behind the one held up.
    private static let duplicate: Float = 0.18, behind: Float = 0.35

    private let world: World, hand: Hand
    /// The card held up for a closer look.
    private var inspecting: Int?
    /// Whether every card shows its face. After skipping they are still turning, and nothing may tell what they are.
    private var allTurned = false

    init(world: World, hand: Hand) {
        self.world = world
        self.hand = hand
        world.calm()
        world.tint = Colours.neutral
        let edge = world.view.w / 2 + 5
        for i in hand.cards.indices {
            hand.cards[i].isVisible = true
            hand.cards[i].flip.to = 0
            hand.cards[i].bendTo = 0
            hand.cards[i].rate = 7 - Float(i) * 0.25
            if i < hand.gone { hand.cards[i].pose.position.x = clamp(hand.cards[i].pose.position.x, -edge, edge) }
        }
    }

    var turnsFreely: Bool { inspecting != nil }

    func tap(_ x: Float, _ y: Float) {
        if inspecting != nil { return inspecting = nil }
        if let i = world.card(at: x, y, of: hand.cards) { inspect(i) }
    }

    /// Holds a card up, or puts back the one that is.
    func press(_ target: Page.Button.Target) {
        switch target {
        case .top: inspecting = nil
        case let .card(i): if inspecting == nil { inspect(i) }
        case .pile, .halfOpen: break
        }
    }

    private func inspect(_ i: Int) { if hand.cards[i].showsFace { inspecting = i } }

    func step(_ dt: Float) {
        layOut(dt)
        hand.step(dt)
        if !allTurned { allTurned = hand.cards.allSatisfy(\.showsFace) }
    }

    private func layOut(_ dt: Float) {
        let view = world.view, lean = world.lean, n = hand.cards.count
        let top = (70 + view.top) / view.points, bottom = (118 + view.bottom) / view.points
        let height = view.h - top - bottom, width = view.w - 24 / view.points
        func scale(_ columns: Int) -> Float {
            let rows = (n + columns - 1) / columns
            return min((width / Float(columns) - SummaryPhase.gap) / Size.cardW, (height / Float(rows) - SummaryPhase.gap) / Size.cardH, 0.62)
        }
        var columns = 2
        for more in 2 ... max(2, n) where scale(more) > scale(columns) + 1e-4 { columns = more }

        let s = scale(columns), rows = (n + columns - 1) / columns, centre = (bottom - top) / 2 + Viewport.middle
        let r = SIMD3(clamp(lean.x, -0.5, 0.5) * 0.6, clamp(lean.y, -0.5, 0.5) * 0.6, 0)
        for i in 0 ..< n {
            let row = i / columns, inRow = row == rows - 1 ? n - row * columns : columns
            if i == inspecting { hand.cards[i].to = Pose(position: [0, Hand.height, 5], rotation: SIMD3(lean, 0), scale: 0.85) } else {
                hand.cards[i].to = Pose(position: [
                    (Float(i % columns) - Float(inRow - 1) / 2) * (Size.cardW * s + SummaryPhase.gap),
                    centre + (Float(rows - 1) / 2 - Float(row)) * (Size.cardH * s + SummaryPhase.gap), 0,
                ], rotation: r, scale: s)
            }
            guard hand.cards[i].showsFace else { continue }
            let lying: Float = !hand.cards[i].info.isNew ? SummaryPhase.duplicate : inspecting != nil ? SummaryPhase.behind : 1
            hand.cards[i].dim += ((i == inspecting ? 1 : lying) - hand.cards[i].dim) * ease(9.75, dt)
        }
    }

    func fill(_ page: inout Page) {
        page.isDone = true
        page.earned = allTurned ? hand.cards.reduce(0) { $0 + $1.info.coins } : nil
        if let i = inspecting {
            let info = hand.cards[i].info
            page.title = info.name
            page.mark = info.mark
            page.hint = "Tap to put it back"
            page.buttons = [button(.top, "\(info.name). Put it back", i)]
            return
        }
        page.hint = allTurned && hand.cards.allSatisfy(\.info.isNew) ? "All new. Tap a card to look closer" : "Tap a card to look closer"
        guard allTurned else { return }
        for (i, card) in hand.cards.enumerated() {
            let info = card.info, place = world.view.onScreen([card.pose.position.x, card.pose.position.y])
            if !info.isNew { page.values.append(.init(id: i, coins: info.coins, place: place, size: Size.cardW * card.pose.scale * world.view.points * 0.2)) }
            page.buttons.append(button(.card(i), "\(info.name), \(info.mark.words). Look closer", i))
        }
    }

    private func button(_ id: Page.Button.Target, _ label: String, _ i: Int) -> Page.Button { .init(id: id, label: label, over: hand.cards[i].pose, view: world.view) }
}

extension Page.Button {
    /// Lies over a card.
    init(id: Target, label: String, over pose: Pose, view: Viewport) {
        self.init(id: id, label: label, place: view.onScreen([pose.position.x, pose.position.y]), size: SIMD2(Size.cardW, Size.cardH) * pose.scale * view.points)
    }
}
