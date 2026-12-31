/// A named moment of the opening, played from its start without a player or a clock, so that it always looks the same.
struct GameScene: Sendable {
    let name: String, about: String
    fileprivate let play: @Sendable (Player) -> Void

    static let all = [
        GameScene(name: "sealed", about: "The sealed pack") { $0.wait(2) },
        GameScene(name: "sealed-turned", about: "The sealed pack, turned by a drag") { p in
            p.wait(2)
            p.press(from: [120, 520], to: [230, 480], in: 0.5)
            p.wait(0.5)
        },
        GameScene(name: "tearing", about: "The pack, torn about half across") { p in
            p.wait(2)
            p.tear(to: 0.5)
        },
        GameScene(name: "tearing-left", about: "The pack, torn from the other side") { p in
            p.wait(2)
            p.press(from: [359, 160], to: [140, 160], in: 0.4)
            p.wait(0.05)
        },
        GameScene(name: "emerging", about: "The cards coming out of the torn pack") { p in
            p.wait(2)
            p.tear(to: 1)
            p.lift()
            p.wait(0.4)
        },
        GameScene(name: "face-down", about: "All cards in the hand, face down") { $0.open() },
        GameScene(name: "card-1", about: "The first card, turned over") { p in
            p.open()
            p.tap()
            p.wait(3)
        },
        GameScene(name: "last-face-down", about: "The last card before it is turned") { p in
            p.open()
            p.toLast()
            p.wait(2)
        },
        GameScene(name: "holo", about: "The holo, straight on") { p in
            p.toHolo()
            p.wait(4)
        },
        GameScene(name: "holo-tilted", about: "The holo, tilted by a drag") { p in
            p.toHolo()
            p.wait(4)
            p.press(from: [150, 480], to: [240, 420], in: 0.4)
            p.wait(0.6)
        },
    ]

    static func named(_ name: String) -> GameScene? { all.first { $0.name == name } }

    /// Leaves the opening as it is at the scene's moment.
    func play(_ opening: Opening) { play(Player(opening)) }

    /// Plays for the player, at 120 steps a second.
    final class Player {
        private let opening: Opening
        private var time: Double = 0, finger = Press.Point(x: 0, y: 0, t: 0)
        private let dt: Double = 1 / 120

        init(_ opening: Opening) { self.opening = opening }

        func wait(_ seconds: Double) {
            for _ in 0 ..< Int((seconds / dt).rounded()) {
                time += dt
                opening.step(Float(dt))
            }
        }

        /// Points are those of a screen of 402 by 812, whatever the size of this one.
        private func point(_ p: SIMD2<Float>) -> Press.Point {
            let v = opening.world.view, middle = v.at(v.width / 2, v.height / 2), usual = Viewport()
            let at = usual.at(p.x, p.y), offset = (at - middle) * v.points
            return Press.Point(x: v.width / 2 + offset.x, y: v.height / 2 - offset.y, t: time)
        }

        /// The finger stays on the screen.
        func press(from: SIMD2<Float>, to: SIMD2<Float>, in seconds: Double) {
            opening.down(point(from))
            let steps = max(1, Int(seconds / dt))
            for i in 1 ... steps {
                wait(dt)
                finger = point(from + (to - from) * Float(i) / Float(steps))
                opening.move(finger)
            }
        }
        func lift() {
            finger.t = time
            opening.up(finger)
        }
        func tap() {
            opening.down(point([201, 365]))
            opening.up(point([201, 365]))
        }
        func flick() {
            press(from: [201, 365], to: [361, 365], in: 0.1)
            lift()
        }
        func tear(to share: Float) {
            press(from: [43, 160], to: [43 + 316 * share, 160], in: 0.6 * Double(share))
            wait(0.3)
        }
        func open() {
            wait(1.5)
            tear(to: 1)
            lift()
            wait(2.5)
        }
        func toLast() {
            while opening.part == .stack {
                tap()
                wait(0.6)
                flick()
                wait(0.4)
            }
        }
        func toHolo() {
            open()
            toLast()
            tap()
        }
    }
}
