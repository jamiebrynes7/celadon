import Drawing

/// What one of the tabs shows, and what the player does with it (Phase in web/src/opening/phase.ts). Places are on the plane of what is
/// drawn, in world units.
protocol TabPhase: AnyObject {
    /// It is the player's now. show must follow.
    func enter()
    /// Another tab is the player's, so it moves out of view, or stays there.
    func leave(for tab: Tabs.Kind)
    /// missing has the pictures that couldn't be had, for which there are stand-ins.
    func show(_ known: Known, without missing: Set<Art>)

    /// Returns whether the finger has something, so that it doesn't tilt everything.
    func down(_ at: SIMD2<Float>) -> Bool
    /// dx and dy are how far the finger has moved, in points.
    func move(_ at: SIMD2<Float>, dx: Float, dy: Float)
    func up(isCancelled: Bool)
    func tap(_ at: SIMD2<Float>)
    /// Presses one of the page's buttons.
    func press(_ target: Page.Button.Target)
    /// Brings what a button stands for into view.
    func reveal(_ target: Page.Button.Target)
    /// Whatever the player holds goes back to its place.
    func putBack()
    /// A drag turns what the player holds all the way round, as far as the finger goes.
    var turnsFreely: Bool { get }

    func step(_ dt: Float)
    /// Whether nothing moves but what always does, a little.
    var isResting: Bool { get }
    func draw(into p: inout Picture)
    var screen: Tabs.Screen { get }
}

extension TabPhase {
    var turnsFreely: Bool { false }
}
