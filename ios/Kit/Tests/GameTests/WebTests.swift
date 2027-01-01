import Drawing
import Foundation
@testable import Game
import Testing

/// Compares the layouts, the timeline of the ball, the list of coming sets, the words of the sync and the pages under a finger with the web game's own, which ios/scripts/web-numbers.ts writes down.
struct WebTests {
    private struct Numbers: Decodable { var layouts: [Layout], stores: [Store], comings: [Coming], catches: [Caught], shelves: [Shelves], binders: [Binder], turns: [Turn], syncs: [Synced] }
    private struct Synced: Decodable { var zone: String, now: Int, sync: Sync, title: String, checked: String }
    private struct Shelves: Decodable { var screen: String, width: Float, height: Float, tabs: Float, count: Int, s: Float, pitch: Float, spines: [[Float]], boards: [Float] }
    private struct Binder: Decodable { var screen: String, width: Float, height: Float, tabs: Float, place: [Float], arrows: [[Float]], near: [Float] }
    /// What fingers do to an open binder. moments has the first page in view, and the angles at the rings and the outer edge and the twist of each in view.
    private struct Turn: Decodable {
        struct Stroke: Decodable { var y: Float, stops: [[Float]], isCancelled: Bool, wait: Int }
        var name: String, page: Int, pages: Int, strokes: [Stroke], turned: [Int], moments: [[[Float]]]
    }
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

    @Test func theSyncIsToldInTheWebGamesWords() throws {
        #expect(!numbers.syncs.isEmpty)
        for web in numbers.syncs {
            let own = SyncWords(web.sync, now: web.now, in: try #require(TimeZone(identifier: web.zone)))
            #expect(own.title == web.title && own.checked == web.checked && own.isStale == web.sync.isStale)
        }
    }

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

    @Test func theBindersStandWhereTheyDoInTheWebGame() {
        #expect(!numbers.shelves.isEmpty)
        for web in numbers.shelves {
            let own = ShelfLayout(Viewport(width: web.width, height: web.height, top: 0, bottom: web.tabs), count: web.count), words: Comment = "\(web.screen) with \(web.count) binders"
            #expect(isClose([own.s, own.pitch] + own.boards, [web.s, web.pitch] + web.boards, 1e-3), words)
            #expect(own.spines.count == web.spines.count && zip(own.spines, web.spines).allSatisfy { isClose([$0.x, $0.y], $1, 1e-3) }, words)
        }
    }

    @Test func theOpenBinderLiesWhereItDoesInTheWebGame() {
        #expect(!numbers.binders.isEmpty)
        for web in numbers.binders {
            let own = BinderLayout(Viewport(width: web.width, height: web.height, top: 0, bottom: web.tabs)), words: Comment = "\(web.screen)"
            #expect(isClose([own.s, own.middle.x, own.middle.y, own.raise], web.place, 1e-3), words)
            #expect(zip(own.arrows, web.arrows).allSatisfy { isClose([$0.x, $0.y], $1, 1e-3) }, words)
            #expect(isClose([own.near.x, own.near.y, own.near.s], web.near, 1e-3), words)
        }
    }

    /// From the finger on the screen to the bend of every page in view.
    @Test func pagesFollowTheFingerAsTheyDoInTheWebGame() throws {
        #expect(!numbers.turns.isEmpty)
        for web in numbers.turns {
            let table = Table(makePack().home, view: Viewport(width: 402, height: 812, top: 0, bottom: 89), lastPages: LastPages(["base1": web.page]))
            table.dt = 1 / 59
            table.openBinder()
            #expect(table.openPage == web.page, "\(web.name)")
            var frame = 0, turned: [Int] = []
            func step() throws {
                table.step()
                defer { frame += 1 }
                guard frame % 6 == 0 else { return }
                let moment = web.moments[frame / 6], pages = try #require(table.pages), words: Comment = "\(web.name), frame \(frame)"
                #expect(pages.count == moment.count - 1, words)
                #expect(zip(pages, moment.dropFirst()).allSatisfy { isClose([$0.curve.root, $0.curve.tip, $0.curve.twist], $1, 5e-3) }, words)
            }
            for stroke in web.strokes {
                table.down(201, stroke.y)
                var dx: Float = 0
                for stop in stroke.stops {
                    let from = dx
                    for i in 1 ... Int(stop[1]) {
                        dx = from + (stop[0] - from) * Float(i) / stop[1]
                        table.move(201 + dx, stroke.y)
                        try step()
                    }
                }
                table.up(201 + dx, stroke.y, isCancelled: stroke.isCancelled)
                let page = table.told.last { $0.hasPrefix("Page ") }.flatMap { Int($0.split(separator: " ")[1]) }
                turned.append(page.map { $0 - 1 } ?? web.page)
                for _ in 0 ..< stroke.wait { try step() }
            }
            #expect(turned == web.turned, "\(web.name)")
            #expect((frame + 5) / 6 == web.moments.count, "\(web.name)")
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
