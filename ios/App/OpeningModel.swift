import Drawing
import Game
import Observation
import QuartzCore
import Rendering
import UIKit

/// Ties an opening to the screen, the sensor, the player's hand and the server.
@Observable
final class OpeningModel {
    private(set) var page = Page()
    /// The colour of the pack's wrapper, such as #2f6a5c.
    let tint: String
    /// It stands still, for a scene to have its picture taken.
    @ObservationIgnored var isFrozen = false

    @ObservationIgnored let renderer: Renderer
    @ObservationIgnored private let motion: MotionSensor
    @ObservationIgnored private var opening: Opening!
    @ObservationIgnored private var last: CFTimeInterval = 0

    init(_ opened: OpenedPack, missing: Set<Art>, session: Session, renderer: Renderer, motion: MotionSensor, haptics: Haptics, seed: UInt64) {
        self.renderer = renderer
        self.motion = motion
        tint = opened.wrapper.tint
        // The session keeps what was turned over in it.
        var opened = opened
        opening = Opening(opened, missing: missing, view: Viewport(), seed: seed, isCalm: UIAccessibility.isReduceMotionEnabled, listener: .init(
            seen: { session.see(&opened, $0) },
            finished: { session.finish(&opened) },
            felt: { haptics.play($0) }
        ))
        haptics.prepare()
        page = opening.page
    }

    /// The cards' pictures are there.
    func load(without missing: Set<Art>) { opening.load(without: missing) }

    func appear() { motion.start() }
    func disappear() { motion.stop() }

    func down(_ p: Touch) { opening.down(p) }
    func move(_ p: Touch) { opening.move(p) }
    func up(_ p: Touch, isCancelled: Bool) { opening.up(p, isCancelled: isCancelled) }
    func press(_ target: Page.Button.Target) { opening.press(target) }
    func skip() { opening.skip() }

    /// One frame. The time is when it will be on screen.
    func draw(on layer: CAMetalLayer, view: Viewport, at time: CFTimeInterval) {
        // After a pause it goes on where it was.
        let dt = min(max(time - last, 0), 0.05)
        last = time
        opening.resize(view)
        if !isFrozen {
            if let (gravity, time) = motion.latest { opening.tilt(gravity: gravity, at: time) }
            opening.step(Float(dt))
            let now = opening.page
            if page != now { page = now }
        }
        guard let drawable = layer.nextDrawable() else { return }
        renderer.draw(opening.picture, view: view, into: drawable.texture, present: { $0.present(drawable) })
    }
}
