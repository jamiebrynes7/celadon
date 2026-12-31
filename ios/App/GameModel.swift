import Metal
import Observation
import QuartzCore
import UIKit

/// Ties the opening to the screen, the sensor and the player's hand.
@Observable
final class GameModel {
    private(set) var words = Words()
    private(set) var rate = ""
    var hasHaptics = UserDefaults.standard.object(forKey: "haptics") as? Bool ?? true { didSet { UserDefaults.standard.set(hasHaptics, forKey: "haptics") } }
    var hasTilt = UserDefaults.standard.object(forKey: "tilt") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(hasTilt, forKey: "tilt")
            followMotion()
        }
    }
    var showsRate = UserDefaults.standard.object(forKey: "rate") as? Bool ?? false { didSet { UserDefaults.standard.set(showsRate, forKey: "rate") } }
    var sharpness = UserDefaults.standard.integer(forKey: "sharpness") == 3 ? 3 : 2 { didSet { UserDefaults.standard.set(sharpness, forKey: "sharpness") } }
    /// It stands still in a scene, to have its picture taken.
    let isPosing: Bool

    @ObservationIgnored let device: MTLDevice
    @ObservationIgnored private let renderer: Renderer
    @ObservationIgnored private let art: Art
    @ObservationIgnored private var opening: Opening
    @ObservationIgnored private let scene: GameScene?
    @ObservationIgnored private let motion = MotionSensor()
    @ObservationIgnored private let haptics = Haptics()
    @ObservationIgnored private let meter = Meter()
    @ObservationIgnored private var pilot: Pilot?
    @ObservationIgnored private var last: CFTimeInterval = 0
    @ObservationIgnored private var seed: UInt64 = 1
    @ObservationIgnored private var posed: CGSize?
    @ObservationIgnored private var shown = 0
    /// The most frames that the screen shows in a second.
    @ObservationIgnored var maximum = 60

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(), let library = device.makeDefaultLibrary() else { throw GameError("This device has no Metal") }
        guard let folder = Bundle.main.url(forResource: "Art", withExtension: nil) else { throw GameError("The app was built without its pictures. Run just ios-art") }
        self.device = device
        art = try Art(folder: folder, device: device, queue: queue)
        renderer = try Renderer(device: device, queue: queue, library: library, art: art)
        opening = Opening(art: art, seed: 1)
        // Launch arguments, such as -scene holo.
        let defaults = UserDefaults.standard
        if let name = defaults.string(forKey: "scene") {
            guard let found = GameScene.named(name) else { throw GameError("There is no scene \(name)") }
            scene = found
        } else { scene = nil }
        isPosing = scene != nil
        begin()
        if let run = defaults.string(forKey: "measure") { measure(run) }
    }

    /// The app is in front again.
    func wake() { haptics.prepare() }

    func begin() {
        seed += 1
        start(Opening(art: art, seed: seed))
    }

    func goToHolo() {
        let next = Opening(art: art, seed: seed)
        next.world.view = opening.world.view
        GameScene.named("holo")?.play(next)
        start(next)
    }

    /// The run's name goes into its report, so that nobody takes an older one for it.
    func measure(_ run: String = "by hand") {
        begin()
        meter.start(run)
        pilot = Pilot()
    }

    private func start(_ next: Opening) {
        next.world.view = opening.world.view
        next.feel = { [weak self] in
            guard let self, hasHaptics else { return }
            haptics.play($0)
        }
        opening = next
        pilot = nil
        followMotion()
        haptics.prepare()
    }

    private func followMotion() {
        if hasTilt, !isPosing { motion.start() } else {
            motion.stop()
            opening.world.tilt.stop()
        }
    }

    func down(_ p: Press.Point) { if pilot == nil, !isPosing { opening.down(p) } }
    func move(_ p: Press.Point) { if pilot == nil { opening.move(p) } }
    func up(_ p: Press.Point, isCancelled: Bool) { if pilot == nil { opening.up(p, isCancelled: isCancelled) } }

    /// One frame. The time is when it will be on screen.
    func draw(on layer: CAMetalLayer, size: CGSize, at time: CFTimeInterval) {
        let began = CACurrentMediaTime(), dt = min(max(time - last, 0), 0.05)
        last = time
        opening.world.view = Viewport(width: Float(size.width), height: Float(size.height))
        if let scene {
            if posed != size {
                let fresh = Opening(art: art, seed: 1)
                fresh.world.view = opening.world.view
                scene.play(fresh)
                opening = fresh
                posed = size
                shown = 0
            }
        } else {
            if let s = motion.latest { opening.world.tilt.follow(gravity: s.gravity, at: s.time) }
            if let pilot, !pilot.fly(opening, dt: dt) {
                self.pilot = nil
                meter.finish(sharpness: sharpness, maximum: maximum)
            }
            opening.step(Float(dt))
            if opening.isOver, pilot == nil { begin() }
        }
        if words != opening.words { words = opening.words }
        guard let drawable = layer.nextDrawable() else { return }
        let meter = meter, part = pilot?.part ?? opening.part.rawValue, cpu = CACurrentMediaTime() - began
        // The simulator can't tell when a frame came on screen.
        #if !targetEnvironment(simulator)
        drawable.addPresentedHandler { @Sendable d in meter.presented(at: d.presentedTime, part: part, cpu: cpu) }
        #endif
        renderer.draw(opening.picture, view: opening.world.view, into: drawable.texture, present: { $0.present(drawable) }, done: { @Sendable gpu in meter.drew(part: part, gpu: gpu) })
        if showsRate, let now = meter.now() { rate = now }
        guard let scene else { return }
        // The first ones may come before the window is all there.
        shown += 1
        if shown == 30 {
            print("posing \(scene.name)")
            fflush(stdout)
        }
    }
}

/// Plays a whole opening as a player would, in the time that it takes, to measure the same thing each time.
final class Pilot {
    private enum Touch { case down, move, up }
    private var plan: [(t: Double, touch: Touch, x: Float, y: Float)] = [], time: Double = 0, next = 0
    private var parts: [(t: Double, name: String)] = [], end: Double = 0
    private(set) var part = "sealed, turned by a finger"

    init() {
        var t = 1.5
        /// Points of a screen of 402 by 812, as in the scenes.
        func drag(_ seconds: Double, _ path: (Float) -> SIMD2<Float>) {
            let steps = Int(seconds * 120)
            for i in 0 ... steps {
                let p = path(Float(i) / Float(steps))
                plan.append((t + seconds * Double(i) / Double(steps), i == 0 ? .down : .move, p.x, p.y))
            }
            t += seconds
            let p = path(1)
            plan.append((t, .up, p.x, p.y))
        }
        func tap() { drag(0.05) { _ in [201, 365] } }
        func sway(_ seconds: Double) { drag(seconds) { let a = $0 * .pi * 2 * Float(seconds / 2.5); return [201 + sin(a) * 130, 420 + sin(a * 1.4) * 90] } }
        parts.append((t, part))
        sway(8)
        t += 1
        parts.append((t, "tearing"))
        drag(2) { [40 + 325 * $0, 160] }
        parts.append((t, "cards come out"))
        t += 2.2
        parts.append((t, "turning and flicking cards"))
        for _ in 0 ..< 10 {
            tap()
            t += 0.7
            drag(0.1) { [201 + 160 * $0, 365] }
            t += 0.45
        }
        parts.append((t, "the holo's show"))
        tap()
        t += 3
        parts.append((t, "holo, tilted by a finger"))
        sway(12)
        end = t + 0.3
    }

    /// False once it is over.
    func fly(_ opening: Opening, dt: Double) -> Bool {
        time += dt
        while next < plan.count, plan[next].t <= time {
            let (t, touch, x, y) = plan[next], v = opening.world.view, middle = v.at(v.width / 2, v.height / 2)
            let offset = (Viewport().at(x, y) - middle) * v.points
            let p = Press.Point(x: v.width / 2 + offset.x, y: v.height / 2 - offset.y, t: t)
            switch touch {
            case .down: opening.down(p)
            case .move: opening.move(p)
            case .up: opening.up(p)
            }
            next += 1
        }
        if let now = parts.last(where: { $0.t <= time }) { part = now.name }
        return time < end
    }
}
