#if targetEnvironment(simulator)
import Foundation
import Game

/// A named scene, played by the app itself in the simulator. `just ios-shots` finds them by their names here. A step has the
/// same name as in web/shots/scenes.ts if it shows the same moment.
private struct Scene {
    let name: String, about: String
    let play: (Director, AppModel) async throws -> Void

    static let all = [
        Scene(name: "connect", about: "The question for the server's address, two refusals, and the Packs tab") { director, app in
            try await director.shoot("asked")
            app.typed = "http://celadon.example.com"
            await app.connect()
            try await director.shoot("not-https")
            // Nothing listens there.
            app.typed = "127.0.0.1:9"
            await app.connect()
            try await director.shoot("no-answer")
            _ = try await director.start("packs")
            try await director.shoot("packs")
        },
        Scene(name: "packs", about: "The Packs tab with three packs to open") { director, _ in
            _ = try await director.start("packs")
            try await director.shoot()
        },
        Scene(name: "piles", about: "The Packs tab with a pile of each set and two half-open packs") { director, _ in
            _ = try await director.start("piles")
            try await director.shoot()
        },
        Scene(name: "empty-table", about: "The Packs tab without a pack") { director, _ in
            _ = try await director.start("store")
            try await director.shoot()
        },
        Scene(name: "later", about: "The two tabs that are still to come") { director, app in
            _ = try await director.start("packs")
            for (tab, name) in [(AppTab.collection, "collection"), (.store, "store")] {
                app.turn(to: tab)
                try await director.pause(0.6)
                try await director.shoot(name)
            }
        },
        Scene(name: "half-open", about: "The Packs tab with a pack to carry on with, and that pack until its next card") { director, _ in
            let game = try await director.start("half-open")
            try await director.shoot("packs")
            try await director.drag(.halfOpen)
            try await director.until("the wrapper") { game.isOpening }
            try await director.pause(0.45)
            try await director.shoot("wrapper")
            try await director.untilFaceDown()
            try await director.shoot("face-down")
            game.press(.top)
            try await director.untilMarked()
            try await director.shoot("card-5")
        },
        Scene(name: "pack", about: "A whole pack, from the drag to the ball to the summary and back") { director, _ in
            let game = try await director.start("packs")
            try await director.shoot("packs")
            try await director.drag(.waiting)
            try await director.pause(1.05)
            try await director.shoot("ball")
            try await director.untilFaceDown()
            try await director.shoot("face-down")
            for card in 1 ..< 11 {
                game.press(.top)
                try await director.untilMarked()
                try await director.shoot("card-\(card)")
                game.press(.top)
                try await director.pause(0.4)
            }
            try await director.pause(0.8)
            try await director.shoot("last-face-down")
            game.press(.top)
            try await director.untilMarked()
            try await director.pause(1)
            try await director.shoot("last-card")
            game.press(.top)
            try await director.untilSummary()
            try await director.shoot("summary")
            game.press(.card(10))
            try await director.pause(1.5)
            try await director.shoot("held-card")
            game.close()
            try await director.untilCounted()
            try await director.shoot("packs-after")
        },
        Scene(name: "catch", about: "How the ball catches a pack, up to its first card") { director, _ in
            let game = try await director.start("packs")
            try await director.drag(.waiting) {
                try await director.shoot("held")
            }
            for (seconds, name) in [(0.62, "light"), (0.6, "shut"), (0.18, "wobble"), (1.3, "swell")] {
                try await director.pause(seconds)
                try await director.shoot(name)
            }
            try await director.until("the cards") { game.isOpening }
            try await director.shoot("burst")
            try await director.untilFaceDown()
            try await director.shoot("face-down")
        },
        Scene(name: "late-answer", about: "A catch while the server takes six seconds to answer") { director, _ in
            _ = try await director.start("packs")
            try await director.demo("openings/late")
            try await director.drag(.waiting)
            try await director.pause(4)
            try await director.shoot("waiting")
            try await director.untilFaceDown()
            try await director.shoot("face-down")
        },
        Scene(name: "refused", about: "A pack that couldn't be opened, so the ball lets it out") { director, _ in
            let game = try await director.start("packs")
            try await director.demo("openings/refuse")
            try await director.drag(.waiting)
            try await director.until("the ball to have it") { game.isBusy }
            try await director.until("the pack to be out") { !game.isBusy }
            try await director.pause(1.5)
            try await director.shoot()
        },
        Scene(name: "news", about: "Coins and a ticket that arrive while the tab is open") { director, _ in
            let game = try await director.start("packs")
            try await director.shoot("before")
            try await director.demo("todoist/complete")
            await game.refresh()
            try await director.pause(1.2)
            try await director.shoot("coins")
            try await director.demo("ticket")
            await game.refresh()
            try await director.pause(1.2)
            try await director.shoot("ticket")
        },
        Scene(name: "coins", about: "The coins of a finished pack, counted into the balance") { director, _ in
            let game = try await director.start("packs")
            try await director.drag(.waiting)
            try await director.untilFaceDown()
            game.skip()
            try await director.untilSummary()
            game.close()
            try await director.pause(0.6)
            try await director.shoot("before")
            try await director.pause(0.4)
            try await director.shoot("counting")
            try await director.untilCounted()
            try await director.shoot("after")
        },
        Scene(name: "skip", about: "A pack whose cards are skipped, up to the summary") { director, _ in
            let game = try await director.start("packs")
            try await director.drag(.waiting)
            try await director.untilFaceDown()
            game.skip()
            try await director.untilSummary()
            try await director.shoot()
        },
    ]
}

/// The app's side of ios/scripts/shots.ts, which starts the demo's situations and takes the pictures when a scene asks for it.
final class Director {
    private struct Problem: Error, CustomStringConvertible { let description: String }

    /// The app was started to play a scene.
    static var fromEnvironment: Director? {
        let environment = ProcessInfo.processInfo.environment
        guard let address = environment["CELADON_DIRECTOR"].flatMap({ URL(string: $0) }), let scene = environment["CELADON_SCENE"] else { return nil }
        return Director(address: address, scene: scene)
    }

    private let address: URL, scene: String
    private weak var app: AppModel?

    private init(address: URL, scene: String) {
        self.address = address
        self.scene = scene
    }

    func play(_ app: AppModel) async {
        self.app = app
        do {
            guard let scene = Scene.all.first(where: { $0.name == scene }) else { throw Problem(description: "there is no scene \(scene)") }
            _ = try await tell("ready")
            try await scene.play(self, app)
            await app.packs?.session.settle()
            _ = try await tell("done")
        } catch { _ = try? await tell("failed", "\(error)") }
    }

    /// Returns what the script answers.
    private func tell(_ what: String, _ words: String = "") async throws -> String {
        var request = URLRequest(url: address.appending(path: what), timeoutInterval: 60)
        request.httpMethod = "POST"
        request.httpBody = Data(words.utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        let answer = String(decoding: data, as: UTF8.self)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem(description: answer) }
        return answer
    }

    // MARK: What scenes do

    /// Begins a situation of the demo, and connects to it as a player would. Returns once the packs lie there.
    fileprivate func start(_ situation: String) async throws -> PacksModel {
        guard let app else { throw Problem(description: "the app is gone") }
        app.typed = try await tell("start", situation)
        await app.connect()
        if let refusal = app.refusal { throw Problem(description: refusal) }
        guard let game = app.packs else { throw Problem(description: "there is no table") }
        try await until("the packs") { if case let .table(page) = game.screen { page.empty != nil || !page.piles.isEmpty } else { false } }
        try await pause(1.5)
        return game
    }

    /// Presses a button of the demo's own page, such as ticket.
    fileprivate func demo(_ button: String) async throws { _ = try await tell("demo", button) }

    fileprivate enum Kind { case waiting, halfOpen }

    /// Drags the first pack of a kind onto the ball, with a finger that touches the screen as a player's does.
    fileprivate func drag(_ kind: Kind, holding: () async throws -> Void = {}) async throws {
        guard let game = app?.packs, case let .table(page) = game.screen, let ball = game.picture.ball?.model.columns.3 else { throw Problem(description: "there is no table") }
        let button = page.buttons.first {
            switch $0.id {
            case .pile: kind == .waiting
            case .halfOpen: kind == .halfOpen
            default: false
            }
        }
        guard let from = button?.place else { throw Problem(description: "there is no such pack") }
        let to = game.view.onScreen([ball.x, ball.y]), steps = 45
        func touch(_ part: Float) -> Touch {
            // It starts and ends slowly.
            let p = from + (to - from) * (part * part * (3 - 2 * part))
            return Touch(x: p.x, y: p.y, t: ProcessInfo.processInfo.systemUptime)
        }
        game.down(touch(0))
        for i in 1 ... steps {
            try await pause(1 / 60)
            game.move(touch(Float(i) / Float(steps)))
        }
        try await pause(0.35)
        try await holding()
        game.up(touch(1), isCancelled: false)
    }

    private var page: Page? { if case let .opening(page) = app?.packs?.screen { page } else { nil } }

    /// Until the card on top lies still, face down.
    fileprivate func untilFaceDown() async throws {
        try await until("the cards") { page?.buttons.isEmpty == false }
        try await pause(1.2)
    }
    fileprivate func untilMarked() async throws {
        try await until("the mark") { page?.mark != nil }
        try await pause(1.5)
    }
    fileprivate func untilSummary() async throws {
        try await until("the summary") { page?.earned != nil }
        try await pause(1.5)
    }
    /// Until the table is back, and the pack's coins are counted.
    fileprivate func untilCounted() async throws {
        try await pause(0.5)
        try await until("the coins") { app?.packs?.coins?.gain == nil }
        try await pause(1)
    }

    fileprivate func pause(_ seconds: Double) async throws { try await Task.sleep(for: .seconds(seconds)) }

    fileprivate func until(_ what: String, _ isSo: () -> Bool) async throws {
        for _ in 0 ..< 2000 {
            if isSo() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw Problem(description: "\(what) didn't come")
    }

    /// Has a picture taken. The game stands still meanwhile.
    fileprivate func shoot(_ step: String = "") async throws {
        app?.packs?.isFrozen = true
        defer { app?.packs?.isFrozen = false }
        _ = try await tell("shoot", step)
    }
}
#endif
