import Drawing
import Foundation

/// How the ball catches a pack (web/src/home/catch.ts). It knows nothing of the pack but that the server has answered, so it
/// can't hint at what is inside.
struct Catch {
    enum Kind: CaseIterable {
        case catching
        /// A torn pack was caught before, so it is only passed on.
        case carryOn
    }

    enum Beat { case open, shut, wobble, click, burst }

    /// When everything happens, in seconds from letting go.
    struct Script {
        typealias Span = (from: Float, to: Float)
        /// The ball is open.
        var open: Float
        /// The pack turns into light, which the ball draws in before the halves shut. Without these it floats over the open ball.
        var glow: Span?, drop: Span?, shut: Span?
        var wobbles: [Float] = []
        /// It goes no further than this until the server has answered.
        var ready: Float
        var click: Float?
        /// The light grows, until the ball bursts open.
        var swell: Span?
        /// Light or darkness covers the table, and then the opening has the screen.
        var cover: Span

        static func of(_ kind: Kind, isCalm: Bool) -> Script {
            switch (kind, isCalm) {
            case (.catching, false): Script(open: 0.26, glow: (0.2, 0.42), drop: (0.4, 0.78), shut: (0.72, 0.92), wobbles: [1.16, 1.54, 1.92], ready: 2.3, click: 2.32, swell: (2.42, 2.77), cover: (2.86, 3.36))
            case (.carryOn, false): Script(open: 0.26, ready: 0.38, cover: (0.38, 0.62))
            // The same for players who want less motion.
            case (.catching, true): Script(open: 0.4, glow: (0.2, 0.6), drop: (0.5, 1), shut: (0.95, 1.3), ready: 1.4, swell: (1.4, 1.65), cover: (1.6, 2.05))
            case (.carryOn, true): Script(open: 0.4, ready: 0.42, cover: (0.42, 0.72))
            }
        }
    }

    /// What the ball and the pack look like at one moment. Everything goes from 0 to 1 unless it says otherwise.
    struct Moment: Equatable {
        /// How far the halves are apart. It goes past 1 for an instant.
        var open: Float = 0
        /// How far the pack has turned into light, and how far the ball has drawn it in.
        var glow: Float = 0, drop: Float = 0
        /// The ball has the pack, so it can't be seen, and it doesn't come out again as a pack.
        var isInside = false
        /// The ball's turn to the left and right, from -1 to 1.
        var wobble: Float = 0
        /// The light of the button.
        var button: Float = 0
        /// The light inside grows before the burst.
        var swell: Float = 0
        /// How far the opening has covered the table.
        var cover: Float = 0
    }

    private static let wobbleTakes: Float = 0.34
    /// Seconds from the server's no until the pack is let out.
    private static let letsOutAfter: Float = 0.22

    private let script: Script, isCalm: Bool
    /// Negative while the pack is still on its way.
    private var t: Float
    private var isAnswered = false
    /// Seconds since the server refused, and since the ball had to wait for it.
    private var refused: Float?, waited: Float = 0

    /// flight is how many seconds the pack takes to get to the ball.
    init(_ kind: Kind, isCalm: Bool, flight: Float = 0) {
        script = .of(kind, isCalm: isCalm)
        self.isCalm = isCalm
        t = -flight
    }

    /// The server opened the pack.
    mutating func answer() { isAnswered = true }

    /// The server didn't open it, so the ball lets it out.
    mutating func refuse() { if refused == nil { refused = 0 } }

    /// Goes on to the burst, or to waiting for the server. Before the halves are shut there is nothing to skip.
    mutating func skip() {
        guard let shut = script.shut, let swell = script.swell, t >= shut.to, refused == nil else { return }
        t = max(t, isAnswered ? swell.from : script.ready)
    }

    var isFlying: Bool { t < 0 }
    /// The opening can take over.
    var isOver: Bool { t >= script.cover.to }
    /// The pack can go back to its pile.
    var isLetOut: Bool { (refused ?? 0) >= Catch.letsOutAfter }

    /// Moves on, and returns what happened on the way.
    mutating func step(_ dt: Float) -> [Beat] {
        if let refused {
            self.refused = refused + dt
            return []
        }
        let before = t
        t = isAnswered ? before + dt : max(before, min(before + dt, script.ready))
        if t == before { waited += dt }
        let now = t
        func passed(_ at: Float?, _ beat: Beat) -> [Beat] { at.map { before < $0 && now >= $0 } == true ? [beat] : [] }
        return (before <= 0 && now > 0 ? [.open] : []) + passed(script.shut?.to, .shut) + script.wobbles.flatMap { passed($0, .wobble) }
            + passed(script.click, .click) + passed(script.swell?.to, .burst)
    }

    /// Goes past 1 and comes back.
    private func spring(_ x: Float) -> Float { 1 + 2.4 * pow(x - 1, 3) + 1.4 * pow(x - 1, 2) }

    var moment: Moment {
        func part(_ span: Script.Span?) -> Float { span.map { smooth($0.from, $0.to, t) } ?? 0 }
        let rise = isCalm ? smooth(0, script.open, t) : spring(clamp(t / script.open, 0, 1))
        let isShut = pow(part(script.shut), 2), burst = script.swell.map { smooth($0.to - 0.02, $0.to + (isCalm ? 0.35 : 0.1), t) } ?? 0
        let out = refused.map { smooth(0, isCalm ? Catch.letsOutAfter : 0.12, $0) } ?? 0

        var wobble: Float = 0, button: Float = 0
        for (i, at) in script.wobbles.enumerated() {
            let part = (t - at) / Catch.wobbleTakes
            guard part > 0, part < 1 else { continue }
            wobble = (i % 2 == 1 ? -1 : 1) * sin(part * .pi * 2) * (1 - part * 0.45)
            button = sin(part * .pi)
        }
        if let click = script.click { button = max(button, smooth(click, click + 0.06, t) * (1 - smooth(click + 0.11, click + 0.46, t))) }
        // It glows steadily while it waits, and more and more before the burst.
        let waiting = smooth(0, 0.4, waited) * (isCalm ? 0.8 : 0.65 + 0.3 * sin(waited * 5)), swelling = part(script.swell)
        return Moment(
            open: max(t > 0 ? rise * (1 - isShut) : 0, burst * 1.25, isShut * out),
            glow: part(script.glow) * (1 - out),
            // Slowly at first, and then all at once.
            drop: script.drop.map { pow(clamp((t - $0.from) / ($0.to - $0.from), 0, 1), 2) * (1 - out) } ?? 0,
            isInside: isShut > 0.98 && out < 0.05,
            wobble: wobble * (1 - out),
            button: max(button, waiting, swelling) * (1 - out),
            swell: swelling,
            cover: part(script.cover)
        )
    }
}
