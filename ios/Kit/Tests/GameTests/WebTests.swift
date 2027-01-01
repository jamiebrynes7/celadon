import Drawing
import Foundation
@testable import Game
import Testing

/// Compares the layouts, the timeline of the ball and the list of coming sets with the web game's own, which ios/scripts/web-numbers.ts writes down.
struct WebTests {
    private struct Numbers: Decodable { var layouts: [Layout], stores: [Store], comings: [Coming], catches: [Caught] }
    private struct Store: Decodable {
        var screen: String, width: Float, height: Float, tabs: Float, count: Int
        var s: Float, pitch: Float, peg: Float, length: Float, near: [Float]
    }
    private struct Coming: Decodable { var known: [SetInfo], unlocked: Int, sets: [[String]] }
    private struct Layout: Decodable {
        var screen: String, width: Float, height: Float, tabs: Float, piles: Int, hasHalfOpen: Bool
        var ball: [Float], places: [[Float]], halfOpen: [Float], packs: [Float], overflow: Float, exit: [Float]
    }
    private struct Caught: Decodable {
        var kind: String, isCalm: Bool, flight: Float?, answers: Double?, refuses: Double?, taps: Double?
        var beats: [Beat], moments: [[Float]]
    }
    private struct Beat: Decodable {
        var frame: Int, name: String
        init(from decoder: any Decoder) throws {
            var both = try decoder.unkeyedContainer()
            frame = try both.decode(Int.self)
            name = try both.decode(String.self)
        }
    }

    private let numbers: Numbers

    init() throws { numbers = try JSONDecoder().decode(Numbers.self, from: Data(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "web-numbers.json"))) }

    private func isClose(_ a: [Float], _ b: [Float], _ by: Float) -> Bool { a.count == b.count && zip(a, b).allSatisfy { abs($0 - $1) < by } }

    @Test func everythingLiesWhereItDoesInTheWebGame() {
        #expect(!numbers.layouts.isEmpty)
        for web in numbers.layouts {
            let own = HomeLayout(Viewport(width: web.width, height: web.height, top: 0, bottom: web.tabs), piles: web.piles, hasHalfOpen: web.hasHalfOpen)
            let words: Comment = "\(web.screen) with \(web.piles) piles, half open: \(web.hasHalfOpen)"
            #expect(isClose([own.ball.x, own.ball.y, own.radius, own.ball.s], web.ball, 1e-3), words)
            #expect(own.piles.count == web.places.count && zip(own.piles, web.places).allSatisfy { isClose([$0.x, $0.y, $0.s], $1, 1e-3) }, words)
            #expect(isClose([own.halfOpen.x, own.halfOpen.y, own.halfOpen.s], web.halfOpen, 1e-3), words)
            #expect(isClose([own.packs.x, own.packs.y, own.packs.w, own.packs.h], web.packs, 1e-3), words)
            #expect(isClose([own.overflow, own.exit.x, own.exit.y], [web.overflow] + web.exit, 1e-3), words)
        }
    }

    @Test func everythingHangsWhereItDoesInTheWebGamesStore() {
        #expect(!numbers.stores.isEmpty)
        for web in numbers.stores {
            let own = StoreLayout(Viewport(width: web.width, height: web.height, top: 0, bottom: web.tabs), count: web.count)
            #expect(isClose([own.s, own.pitch, own.peg, own.length], [web.s, web.pitch, web.peg, web.length], 1e-3), "\(web.screen) with \(web.count) pegs")
            #expect(isClose([own.near.x, own.near.y, own.near.s], web.near, 1e-3), "\(web.screen) with \(web.count) pegs")
        }
    }

    @Test func theSameSetsAreStillToCome() {
        #expect(!numbers.comings.isEmpty)
        for web in numbers.comings {
            let home = HomeInfo(
                store: .init(nextPurchase: 1, coinPrice: 60, lanes: web.known.prefix(web.unlocked).map { .init(set: $0, lastPurchase: 0) }),
                sets: web.known.enumerated().map { .init(set: $1, seen: $0 + 3, needed: 32) }
            )
            #expect(ComingSet.after(home).map { [$0.set.id, $0.set.name, $0.condition.words] } == web.sets)
        }
    }

    /// The app draws below the status bar too, and the web game begins there. All that lies on the table is in the same place.
    @Test func theStatusBarMovesNothing() {
        let web = HomeLayout(Viewport(width: 402, height: 812, top: 0, bottom: 89), piles: 2, hasHalfOpen: true)
        let app = HomeLayout(Viewport(width: 402, height: 874, top: 62, bottom: 89), piles: 2, hasHalfOpen: true)
        let down = Float(62) / 2 / Viewport().points
        #expect(isClose([app.radius, app.ball.s, app.ball.y + down], [web.radius, web.ball.s, web.ball.y], 1e-3))
        #expect(zip(app.piles + [app.halfOpen], web.piles + [web.halfOpen]).allSatisfy { isClose([$0.x, $0.y + down, $0.s], [$1.x, $1.y, $1.s], 1e-3) })
        let store = StoreLayout(Viewport(width: 402, height: 874, top: 62, bottom: 89), count: 3), onWeb = StoreLayout(Viewport(width: 402, height: 812, top: 0, bottom: 89), count: 3)
        #expect(isClose([store.s, store.peg + down], [onWeb.s, onWeb.peg], 1e-3))
    }

    @Test func theBallDoesTheSameAtTheSameMoments() {
        #expect(!numbers.catches.isEmpty)
        for web in numbers.catches {
            var own = Catch(web.kind == "catch" ? .catching : .carryOn, isCalm: web.isCalm, flight: web.flight ?? 0)
            var beats: [(frame: Int, name: String)] = [], frame = 0
            let words: Comment = "\(web.kind), calm: \(web.isCalm), answers: \(String(describing: web.answers)), refuses: \(String(describing: web.refuses)), taps: \(String(describing: web.taps))"
            func isNow(_ seconds: Double?) -> Bool { seconds.map { Int(($0 * 59).rounded()) == frame } ?? false }
            for sample in web.moments {
                for i in 0 ..< 6 {
                    if isNow(web.answers) { own.answer() }
                    if isNow(web.refuses) { own.refuse() }
                    if isNow(web.taps) { own.skip() }
                    beats += own.step(1 / 59).map { (frame, "\($0)") }
                    frame += 1
                    guard i == 0 else { continue }
                    let m = own.moment
                    #expect(isClose([m.open, m.glow, m.drop, m.isInside ? 1 : 0, m.wobble, m.button, m.swell, m.cover], sample, 2e-3), words)
                }
            }
            #expect(beats.map(\.name) == web.beats.map(\.name), words)
            #expect(beats.map(\.frame) == web.beats.map(\.frame), words)
        }
    }
}
