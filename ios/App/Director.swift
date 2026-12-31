#if targetEnvironment(simulator)
import Foundation
import Game

/// A named scene, played by the app itself in the simulator. `just ios-shots` finds them by their names here. A step has the
/// same name as in web/shots/scenes.ts if it shows the same moment.
private struct Scene {
    let name: String, about: String
    let play: (Director, AppModel) async throws -> Void

    static let all = [
        Scene(name: "connect", about: "The question for the server's address, two refusals, and the list") { director, app in
            try await director.shoot("asked")
            app.typed = "http://celadon.example.com"
            await app.connect()
            try await director.shoot("not-https")
            // Nothing listens there.
            app.typed = "127.0.0.1:9"
            await app.connect()
            try await director.shoot("no-answer")
            try await director.start("packs", app)
            try await director.shoot("packs")
        },
        Scene(name: "half-open", about: "The list with a pack to carry on with, and that pack until its next card") { director, app in
            try await director.start("half-open", app)
            try await director.shoot("packs")
            let game = try await director.open(.halfOpen, app)
            try await director.pause(0.45)
            try await director.shoot("wrapper")
            try await director.until("the cards") { !game.page.buttons.isEmpty }
            try await director.pause(1.2)
            try await director.shoot("face-down")
            game.press(.top)
            try await director.until("the mark") { game.page.mark != nil }
            try await director.pause(1.5)
            try await director.shoot("card-5")
        },
        Scene(name: "pack", about: "A whole pack, from the first tap to the summary and back") { director, app in
            try await director.start("packs", app)
            try await director.shoot("packs")
            let game = try await director.open(.waiting, app)
            try await director.pause(1)
            try await director.shoot("wrapper")
            try await director.until("the cards") { !game.page.buttons.isEmpty }
            try await director.pause(1.2)
            try await director.shoot("face-down")
            for card in 1 ..< 11 {
                game.press(.top)
                try await director.until("the mark") { game.page.mark != nil }
                try await director.pause(1.5)
                try await director.shoot("card-\(card)")
                game.press(.top)
                try await director.pause(0.4)
            }
            try await director.pause(0.8)
            try await director.shoot("last-face-down")
            game.press(.top)
            try await director.until("the mark") { game.page.mark != nil }
            try await director.pause(2.5)
            try await director.shoot("last-card")
            game.press(.top)
            try await director.until("the summary") { game.page.earned != nil }
            try await director.pause(1.5)
            try await director.shoot("summary")
            game.press(.card(10))
            try await director.pause(1.5)
            try await director.shoot("held-card")
            app.close()
            try await director.pause(1)
            try await director.shoot("packs-after")
        },
        Scene(name: "skip", about: "A pack whose cards are skipped, up to the summary") { director, app in
            try await director.start("packs", app)
            let game = try await director.open(.waiting, app)
            try await director.until("the cards") { !game.page.buttons.isEmpty }
            game.skip()
            try await director.until("the summary") { game.page.earned != nil }
            try await director.pause(1.5)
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
            await app.connection?.session.settle()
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

    /// Begins a situation of the demo, and connects to it as a player would.
    fileprivate func start(_ situation: String, _ app: AppModel) async throws {
        app.typed = try await tell("start", situation)
        await app.connect()
        if let refusal = app.refusal { throw Problem(description: refusal) }
        try await pause(1)
    }

    fileprivate enum Kind { case waiting, halfOpen }

    /// Opens the pack that is first in the list.
    fileprivate func open(_ kind: Kind, _ app: AppModel) async throws -> OpeningModel {
        let home = app.connection?.session.home
        let choice: Session.Choice? = switch kind {
        case .waiting: (home?.waiting.last?.id).map { .waiting($0) }
        case .halfOpen: (home?.halfOpen.last?.id).map { .halfOpen($0) }
        }
        guard let choice else { throw Problem(description: "there is no such pack") }
        await app.open(choice)
        guard let game = app.opening else { throw Problem(description: app.connection?.session.trouble ?? "the pack didn't open") }
        return game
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
        app?.opening?.isFrozen = true
        defer { app?.opening?.isFrozen = false }
        _ = try await tell("shoot", step)
    }
}
#endif
