#if targetEnvironment(simulator) || DIRECTED
import Client
import Foundation
import Game
import Metal
import os
import Phone
import QuartzCore
import UIKit

/// A named scene, played by the app itself: in the simulator, and on a phone in the build of `just ios-measure`, which alone has
/// DIRECTED. `just ios-shots` finds them by their names here. A step has the same name as in web/shots/scenes.ts if it shows the
/// same moment.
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
        Scene(name: "settings", about: "The settings page, its reminder, its licences, and the tab afterwards") { director, app in
            _ = try await director.start("packs", expiresIn: 365)
            try await director.openSettings()
            try await director.shoot()
            await app.reminder.turn(true)
            try await director.pause(0.5)
            try await director.shoot("reminder-on")
            app.settingsPath = [.licences]
            try await director.pause(1)
            try await director.shoot("licences")
            app.closeSettings()
            try await director.pause(1.5)
            try await director.shoot("packs-after")
        },
        Scene(name: "settings-address", about: "The question for another address over the settings, given up and then answered") { director, app in
            _ = try await director.start("packs", expiresIn: 365)
            app.tilt(false)
            try await director.openSettings()
            app.askForAddress()
            try await director.pause(1)
            try await director.shoot("asked")
            app.keepAddress()
            try await director.pause(1)
            try await director.shoot("given-up")
            try await director.connectToOther()
            try await director.pause(2)
            try await director.shoot("other-server")
            try await director.openSettings()
            try await director.shoot("tilt-kept")
        },
        Scene(name: "settings-todoist-broken", about: "The settings page while Todoist can’t be read") { director, _ in
            let game = try await director.start("packs", expiresIn: 365)
            try await director.demo("todoist/break")
            await game.refresh()
            try await director.until("the broken sync") { game.sync?.isStale == true }
            try await director.openSettings()
            try await director.shoot()
        },
        Scene(name: "settings-without-todoist", about: "The settings page of a server that doesn’t read Todoist") { director, _ in
            _ = try await director.start("without-todoist", expiresIn: 365)
            try await director.openSettings()
            try await director.shoot()
        },
        Scene(name: "settings-declined", about: "The settings page after the player declined notifications") { director, app in
            _ = try await director.start("packs", expiresIn: 365, allowsReminder: false)
            try await director.openSettings()
            await app.reminder.turn(true)
            try await director.pause(0.5)
            try await director.shoot()
        },
        Scene(name: "settings-near", about: "The settings page nine days before the app stops opening") { director, app in
            _ = try await director.start("packs", expiresIn: 9)
            await app.reminder.turn(true)
            try await director.openSettings()
            try await director.shoot()
        },
        Scene(name: "settings-notifications", about: "The switch for the server’s notifications, off and then on, and a test that Apple takes and one that it refuses") { director, app in
            let server = StagedPushServer()
            _ = try await director.start("packs", expiresIn: 365, sending: server)
            try await director.openSettings()
            try await director.shoot("off")
            await app.notifications?.turn(true)
            try await director.pause(0.5)
            try await director.shoot("on")
            server.isWaiting = true
            let test = Task { await app.notifications?.test() }
            try await director.pause(0.5)
            try await director.shoot("test-underway")
            server.isWaiting = false
            await test.value
            try await director.pause(0.5)
            try await director.shoot("test-taken")
            server.reason = "BadDeviceToken"
            await app.notifications?.test()
            try await director.pause(0.5)
            try await director.shoot("test-refused")
        },
        Scene(name: "settings-notifications-declined", about: "The settings page after the player declined the server’s notifications") { director, app in
            _ = try await director.start("packs", expiresIn: 365, sending: StagedPushServer(), allowsPush: false)
            try await director.openSettings()
            await app.notifications?.turn(true)
            try await director.pause(0.5)
            try await director.shoot()
        },
        Scene(name: "settings-notifications-unreachable", about: "The switch for notifications while the server can’t be reached: before it was turned, and turned on and off") { director, app in
            let server = StagedPushServer()
            server.isOutOfReach = true
            _ = try await director.start("packs", expiresIn: 365, sending: server)
            try await director.openSettings()
            try await director.shoot("unknown")
            server.isOutOfReach = false
            await app.notifications?.look()
            server.isOutOfReach = true
            await app.notifications?.turn(true)
            try await director.pause(0.5)
            try await director.shoot("not-saved")
            await app.notifications?.turn(false)
            try await director.pause(0.5)
            try await director.shoot("not-removed")
        },
        Scene(name: "notification-tap", about: "The store after a tap on a notification, from behind the settings") { director, app in
            let game = try await director.start("store", expiresIn: 365)
            try await director.openSettings()
            app.visitStore()
            try await director.until("the wall") { if case let .store(page) = game.screen { !page.buttons.isEmpty } else { false } }
            try await director.pause(2)
            try await director.shoot()
        },
        Scene(name: "settings-no-expiry", about: "The settings page of a build that doesn’t expire, as in the simulator") { director, _ in
            _ = try await director.start("packs")
            try await director.openSettings()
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
        Scene(name: "collection", about: "The shelf with a binder per set, of which three open") { director, _ in
            try await director.startCollection("binders")
            try await director.shoot()
        },
        Scene(name: "binder", about: "Jungle’s binder from the tap to its open page, and back onto the shelf") { director, _ in
            let game = try await director.startCollection("binders")
            try await director.tap(.spine("base2"))
            for (seconds, step) in [(0.4, "pulled-out"), (0.5, "cover"), (0.5, "opening")] {
                try await director.pause(seconds)
                try await director.shoot(step)
            }
            try await director.untilPages()
            try await director.shoot("open")
            game.press(.shelf)
            try await director.pause(0.6)
            try await director.shoot("closing")
            try await director.until("the shelf to rest") { game.isResting }
            try await director.shoot("shelf")
        },
        Scene(name: "locked-binder", about: "A binder that isn’t ready yet, which rocks and stays") { director, _ in
            let game = try await director.startCollection("binders")
            try await director.tap(.spine("base5"))
            try await director.pause(0.1)
            try await director.shoot("rocking")
            try await director.until("the shelf to rest") { game.isResting }
            try await director.shoot("still")
        },
        Scene(name: "page-turn", about: "A page that a finger turns, and the way back with the arrow") { director, _ in
            let game = try await director.openBinder("base1")
            try await director.swipe(from: [330, 560], by: -230) { try await director.shoot("bent") }
            try await director.until("the page to lie still") { game.isResting }
            try await director.pause(1)
            try await director.shoot("turned")
            try await director.tap(.turn(-1))
            try await director.pause(0.3)
            try await director.shoot("back")
            try await director.until("the page to lie still") { game.isResting }
            try await director.shoot("first")
        },
        Scene(name: "page-early", about: "A page that is let go of too early and falls back, and the first one, which only gives a little") { director, _ in
            let game = try await director.openBinder("base1")
            try await director.swipe(from: [330, 560], by: -60) { try await director.shoot("lifted") }
            try await director.until("the page to lie still") { game.isResting }
            try await director.shoot("fallen")
            game.press(.turn(1))
            try await director.until("the page to lie still") { game.isResting }
            game.press(.turn(-1))
            try await director.until("the page to lie still") { game.isResting }
            for _ in 0 ..< 11 { game.press(.turn(1)) }
            try await director.pause(2.5)
            try await director.swipe(from: [330, 560], by: -230) { try await director.shoot("last") }
            try await director.until("the page to lie still") { game.isResting }
        },
        Scene(name: "held-card", about: "A holo that is held up, turned with a finger and put back into its pocket") { director, _ in
            let game = try await director.openBinder("base1")
            try await director.tap(.pocket(3))
            try await director.until("the card") { director.collection?.held != nil }
            try await director.pause(1.5)
            try await director.shoot("near")
            try await director.swipe(from: [200, 440], by: 70) { try await director.shoot("turned") }
            try await director.pause(0.6)
            try await director.tap(.held)
            try await director.pause(0.3)
            try await director.shoot("returning")
            try await director.until("the card to be back") { game.isResting }
            try await director.shoot("back")
        },
        Scene(name: "store", about: "The Store tab with tickets and coins to spend") { director, _ in
            try await director.startStore("store")
            try await director.shoot()
        },
        Scene(name: "three-sets", about: "The store with all three sets on sale, from the first peg to the last") { director, _ in
            try await director.startStore("three-sets")
            try await director.shoot("first")
            try await director.reveal("base3")
            try await director.shoot("third")
            try await director.reveal("base4")
            try await director.shoot("last")
        },
        Scene(name: "store-offer", about: "A pack taken off its peg with the ways to pay, one that can't be afforded, and the pack put back") { director, _ in
            let game = try await director.startStore("packs")
            try await director.takeNear("base1")
            try await director.shoot("near")
            try await director.turnNear { try await director.shoot("turned") }
            game.press(.near)
            try await director.pause(1.2)
            try await director.shoot("back")
        },
        Scene(name: "store-buy", about: "A purchase with a ticket, from the tap to the next pack in front, one with coins, and both under Packs") { director, _ in
            let game = try await director.startStore("three-sets")
            try await director.shoot("before")
            try await director.takeNear("base1")
            try await director.shoot("near")
            await game.pay(with: .ticket)
            try await director.pause(0.25)
            try await director.shoot("dropping")
            try await director.pause(2)
            try await director.shoot("next")
            try await director.takeNear("base1")
            await game.pay(with: .coins)
            try await director.pause(2)
            try await director.shoot("after-coins")
            game.turn(to: .packs)
            try await director.pause(2)
            try await director.shoot("packs")
        },
        Scene(name: "store-refused", about: "A purchase after another device took a pack: it is refused, and the next try works") { director, _ in
            let game = try await director.startStore("three-sets")
            try await director.takeNear("base1")
            try await director.demo("take/base2")
            await game.pay(with: .ticket)
            try await director.pause(1.5)
            try await director.shoot("refused")
            try await director.takeNear("base1")
            await game.pay(with: .ticket)
            try await director.pause(2)
            try await director.shoot("again")
        },
        Scene(name: "store-lost", about: "A purchase that was saved but whose answer is lost, and one that the server never got") { director, _ in
            let game = try await director.startStore("three-sets")
            try await director.demo("purchases/lost")
            try await director.takeNear("base1")
            await game.pay(with: .ticket)
            try await director.pause(1.5)
            try await director.shoot("after-all")
            try await director.demo("purchases/refuse")
            try await director.takeNear("base1")
            await game.pay(with: .ticket)
            try await director.pause(1.5)
            try await director.shoot("not-bought")
        },
        Scene(name: "store-hanger", about: "The next set's hanger, and its back, which says how many cards it still takes") { director, _ in
            try await director.startStore("store")
            try await director.reveal("base2")
            try await director.shoot("front")
            try await director.tap(.peg("base2"))
            try await director.pause(1.5)
            try await director.shoot("back")
        },
        Scene(name: "unlock", about: "Jungle arrives in the store after the pack that completes Base Set, and its gift goes under Packs") { director, _ in
            let game = try await director.start("before-jungle")
            try await director.drag(.waiting)
            try await director.untilFaceDown()
            game.skip()
            try await director.untilSummary()
            try await director.shoot("summary")
            game.close()
            try await director.until("the banner") { if case let .store(page) = game.screen { page.banner != nil } else { false } }
            try await director.pause(3)
            try await director.shoot("gift")
            try await director.tap(.peg("base2"))
            try await director.pause(2)
            try await director.shoot("taken")
            game.turn(to: .packs)
            try await director.pause(2)
            try await director.shoot("packs")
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
        Scene(name: "switches", about: "Every switch between two tabs, twice over, to measure") { director, _ in
            let game = try await director.start("piles")
            // Each of the six ways once, and back where it began.
            for round in 1 ... 2 {
                for tab in [Tabs.Kind.store, .collection, .packs, .collection, .store, .packs] {
                    try await director.measure("\(game.tab) to \(tab), \(round == 1 ? "first" : "later")", for: 1.5) { game.turn(to: tab) }
                }
            }
        },
        Scene(name: "scrolling", about: "The store’s wall from one end to the other and back, to measure") { director, _ in
            try await director.startStore("piles")
            for _ in 1 ... 3 {
                for across: Float in [-300, -300, 300, 300] {
                    try await director.measure("scrolling", for: 1) { try await director.swipe(from: [across < 0 ? 350 : 50, 500], by: across) {} }
                }
            }
        },
        Scene(name: "pages", about: "Pages of a binder, turned with a finger and back with the arrow, to measure") { director, _ in
            _ = try await director.openBinder("base1")
            for _ in 1 ... 4 { try await director.measure("turning a page", for: 1.5) { try await director.swipe(from: [330, 560], by: -230) {} } }
            for _ in 1 ... 4 { try await director.measure("turning back", for: 1.5) { try await director.tap(.turn(-1)) } }
        },
        Scene(name: "opening", about: "A pack from the drag to the summary, to measure") { director, _ in
            let game = try await director.start("packs")
            try await director.measure("the drag and the ball", for: 0) {
                try await director.drag(.waiting)
                try await director.untilFaceDown()
            }
            try await director.measure("the cards", for: 0) {
                for _ in 1 ... 3 {
                    game.press(.top)
                    try await director.untilMarked()
                    game.press(.top)
                    try await director.pause(0.4)
                }
            }
            try await director.measure("the summary", for: 1) {
                game.skip()
                try await director.untilSummary()
            }
            try await director.measure("back to the table", for: 2) { game.close() }
        },
    ]
}

/// Answers as iOS would, without its question, which no scene could tap away.
private final class StagedNotifier: Notifier {
    private let allows: Bool
    private var wasAsked = false
    init(allows: Bool) { self.allows = allows }
    func isAllowed() async -> Bool? { wasAsked ? allows : nil }
    func ask() async -> Bool {
        wasAsked = true
        return allows
    }
    func plan(_: Reminder.Message, at _: Date) async throws {}
    func cancel() {}
}

/// The same for the server's notifications. Apple never hears of this phone.
private final class StagedPushPhone: PushPhone {
    private let permission: StagedNotifier
    init(allows: Bool) { permission = StagedNotifier(allows: allows) }
    func isAllowed() async -> Bool? { await permission.isAllowed() }
    func ask() async -> Bool { await permission.ask() }
    func register() async throws -> PushDevice { PushDevice(token: Data([1]), environment: .sandbox) }
}

/// A server that sends to the app, as the demo's doesn't. Nothing comes of it.
@MainActor private final class StagedPushServer: NotificationServer {
    var isOutOfReach = false
    /// It hasn't sent the test yet.
    var isWaiting = false
    /// Apple's, for refusing a test.
    var reason: String?

    private func answer() throws { if isOutOfReach { throw URLError(.cannotConnectToHost) } }
    func sendsToApp() async throws -> Bool {
        try answer()
        return true
    }
    func save(_: PushDevice) async throws { try answer() }
    func remove(_: PushDevice) async throws { try answer() }
    func test(_: PushDevice) async throws -> TestOutcome {
        while isWaiting { try await Task.sleep(for: .milliseconds(10)) }
        try answer()
        return TestOutcome(isTaken: reason == nil, reason: reason)
    }
}

#if DIRECTED
/// What ios/scripts/measure.ts is told of a moment, where Shown is the same. The times are in milliseconds since it began.
private struct Measured: Encodable {
    struct Frame: Encodable { let shown: Double?, worked: Double, drawn: Double, isFirst: Bool, isResting: Bool }
    let name: String, rate: Int, frames: [Frame]
}

/// When each frame came on the screen, and what it took. Only a phone can say.
nonisolated enum ShownFrames {
    final class Frame: @unchecked Sendable {
        /// When it came on the screen, or 0 if it never did.
        fileprivate(set) var shown: CFTimeInterval = 0
        /// The first picture of a tab that came into view.
        let isFirst: Bool
        /// While the game rests, it draws fewer on purpose.
        let isResting: Bool
        /// The seconds that the main thread has worked so far, on this and on everything else.
        let worked = ShownFrames.worked()
        var commands: MTLCommandBuffer?
        init(isFirst: Bool, isResting: Bool) {
            self.isFirst = isFirst
            self.isResting = isResting
        }
    }
    /// The seconds that the thread which asks has worked so far.
    static func worked() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9 }

    private static let frames = OSAllocatedUnfairLock(initialState: [Frame]())

    static func watch(_ drawable: CAMetalDrawable, isFirst: Bool, isResting: Bool) -> Frame {
        let frame = Frame(isFirst: isFirst, isResting: isResting)
        drawable.addPresentedHandler { @Sendable in frame.shown = $0.presentedTime }
        frames.withLock { $0.append(frame) }
        return frame
    }

    static func take() -> [Frame] {
        frames.withLock { frames in
            defer { frames = [] }
            return frames
        }
    }
}
#endif

/// The app's side of ios/scripts/director.ts, which starts the demo's situations, and takes the pictures or keeps the numbers when a
/// scene asks for it.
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
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = false }
        do {
            guard let scene = Scene.all.first(where: { $0.name == scene }) else { throw Problem(description: "there is no scene \(scene)") }
            _ = try await tell("ready")
            try await scene.play(self, app)
            await app.stage?.game.finishSaving()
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
    fileprivate func start(_ situation: String, expiresIn days: Int? = nil, allowsReminder: Bool = true, sending server: StagedPushServer? = nil, allowsPush: Bool = true) async throws -> GameModel {
        guard let app else { throw Problem(description: "the app is gone") }
        if let days { app.replaceReminder(.on(.now.addingTimeInterval(Double(days) * 86400)), StagedNotifier(allows: allowsReminder)) }
        app.typed = try await tell("start", situation)
        await app.connect()
        if let refusal = app.refusal { throw Problem(description: refusal) }
        if let server { app.replaceNotifications(server, StagedPushPhone(allows: allowsPush)) }
        guard let game = app.stage?.game else { throw Problem(description: "there is no table") }
        try await until("the packs") { if case let .table(page) = game.screen { page.empty != nil || !page.piles.isEmpty } else { false } }
        try await pause(1.5)
        return game
    }

    /// Presses the gear, and waits until the page lies still.
    fileprivate func openSettings() async throws {
        app?.showSettings()
        try await until("the settings") { app?.isShowingSettings == true }
        try await pause(1.5)
    }

    /// Asks for another address, and answers with the same server under another name, which counts as another one.
    fileprivate func connectToOther() async throws {
        guard let app, let before = app.stage else { throw Problem(description: "the app is gone") }
        app.askForAddress()
        app.typed = app.typed.replacing("127.0.0.1", with: "localhost")
        await app.connect()
        try await until("the other server") { if let stage = app.stage, stage !== before, case let .table(page) = stage.game.screen { !page.piles.isEmpty } else { false } }
    }

    /// Those of a new phone.
    func newSettings() -> PhoneSettings {
        let name = "Scene"
        UserDefaults().removePersistentDomain(forName: name)
        return PhoneSettings(UserDefaults(suiteName: name)!)
    }
    /// One that iOS never hears of.
    func newReminder(_ settings: PhoneSettings) -> Reminder { Reminder(expiry: .ofThisApp(), settings: settings, notifier: StagedNotifier(allows: true)) }

    /// The same, and goes to the store.
    @discardableResult fileprivate func startStore(_ situation: String) async throws -> GameModel {
        let game = try await start(situation)
        game.turn(to: .store)
        try await until("the wall") { if case let .store(page) = game.screen { !page.buttons.isEmpty } else { false } }
        try await pause(2)
        return game
    }

    /// The same, and goes to the collection.
    @discardableResult fileprivate func startCollection(_ situation: String) async throws -> GameModel {
        let game = try await start(situation)
        game.turn(to: .collection)
        try await until("the shelf") { collection?.buttons.isEmpty == false }
        try await pause(2)
        return game
    }

    /// The same, and opens a binder.
    fileprivate func openBinder(_ set: String) async throws -> GameModel {
        let game = try await startCollection("binders")
        try await tap(.spine(set))
        try await untilPages()
        return game
    }

    fileprivate var collection: CollectionPage? { if case let .collection(page) = app?.stage?.game.screen { page } else { nil } }

    /// Until the open page has its cards.
    fileprivate func untilPages() async throws {
        try await until("the open binder") { collection?.total != nil && app?.stage?.game.isResting == true }
        try await pause(1.2)
    }

    /// Moves a finger sideways, and holds it there for a moment.
    fileprivate func swipe(from: SIMD2<Float>, by across: Float, holding: () async throws -> Void) async throws {
        guard let game = app?.stage?.game else { throw Problem(description: "there is no game") }
        game.down(touch(at: from))
        for i in 1 ... 30 {
            try await pause(1 / 60)
            let part = Float(i) / 30
            game.move(touch(at: from + [across * part * part * (3 - 2 * part), 0]))
        }
        try await pause(0.3)
        try await holding()
        game.up(touch(at: from + [across, 0]))
    }

    /// Taps what a button lies over, with a finger that touches the screen as a player's does.
    fileprivate func tap(_ target: Page.Button.Target) async throws {
        guard let game = app?.stage?.game, let place = buttons(of: game.screen).first(where: { $0.id == target })?.place else { throw Problem(description: "there is no \(target)") }
        game.down(touch(at: place))
        try await pause(0.06)
        game.up(touch(at: place))
    }

    private func buttons(of screen: Tabs.Screen) -> [Page.Button] {
        switch screen {
        case let .collection(page): page.buttons
        case let .store(page): page.buttons
        case let .table(page): page.buttons
        case let .opening(page): page.buttons
        }
    }

    /// Scrolls to a set's peg, and waits until what hangs there is still.
    fileprivate func reveal(_ set: String) async throws {
        guard let game = app?.stage?.game else { throw Problem(description: "there is no store") }
        game.reveal(.peg(set))
        try await pause(0.3)
        try await until("the wall to rest") { game.isResting }
    }

    /// Has a set's pack near, unless one is there already.
    fileprivate func takeNear(_ set: String) async throws {
        guard case let .store(page) = app?.stage?.game.screen, page.offer == nil else { return }
        try await tap(.peg(set))
        try await until("the ways to pay") { if case let .store(page) = app?.stage?.game.screen { page.offer != nil } else { false } }
        try await pause(1.2)
    }

    /// Turns the pack that is near with a finger, and holds it there for a moment.
    fileprivate func turnNear(holding: () async throws -> Void) async throws {
        guard let stage = app?.stage else { throw Problem(description: "there is no store") }
        let middle = SIMD2(stage.view.width / 2, stage.view.height * 0.45)
        stage.game.down(touch(at: middle))
        for i in 1 ... 30 {
            try await pause(1 / 60)
            stage.game.move(touch(at: middle + [Float(i) * 3, 0]))
        }
        try await pause(0.3)
        try await holding()
        stage.game.up(touch(at: middle + [90, 0]))
    }

    private func touch(at p: SIMD2<Float>) -> Touch { Touch(x: p.x, y: p.y, t: ProcessInfo.processInfo.systemUptime) }

    /// Presses a button of the demo's own page, such as ticket.
    fileprivate func demo(_ button: String) async throws { _ = try await tell("demo", button) }

    fileprivate enum Kind { case waiting, halfOpen }

    /// Drags the first pack of a kind onto the ball, with a finger that touches the screen as a player's does.
    fileprivate func drag(_ kind: Kind, holding: () async throws -> Void = {}) async throws {
        guard let stage = app?.stage, case let .table(page) = stage.game.screen, let ball = stage.game.picture.ball?.model.columns.3 else { throw Problem(description: "there is no table") }
        let button = page.buttons.first {
            switch $0.id {
            case .pile: kind == .waiting
            case .halfOpen: kind == .halfOpen
            default: false
            }
        }
        guard let from = button?.place else { throw Problem(description: "there is no such pack") }
        let game = stage.game, to = stage.view.onScreen([ball.x, ball.y]), steps = 45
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

    private var page: Page? { if case let .opening(page) = app?.stage?.game.screen { page } else { nil } }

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
        try await until("the coins") { app?.stage?.game.coins?.gain == nil }
        try await pause(1)
    }

    /// Plays something, and tells what each frame took until so many seconds after it.
    fileprivate func measure(_ moment: String, for after: Double, _ play: () async throws -> Void) async throws {
        #if DIRECTED
        _ = ShownFrames.take()
        let start = CACurrentMediaTime(), worked = ShownFrames.worked()
        #endif
        try await play()
        try await pause(after)
        #if DIRECTED
        let ms = { (seconds: Double) in seconds * 1000 }
        let frames = ShownFrames.take().map { f in
            Measured.Frame(shown: f.shown == 0 ? nil : ms(f.shown - start), worked: ms(f.worked - worked), drawn: ms(f.commands.map { $0.gpuEndTime - $0.gpuStartTime } ?? 0), isFirst: f.isFirst, isResting: f.isResting)
        }
        let rate = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen.maximumFramesPerSecond }.first ?? 60
        _ = try await tell("measured", String(decoding: JSONEncoder().encode(Measured(name: moment, rate: rate, frames: frames)), as: UTF8.self))
        #endif
        try await pause(0.5)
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
        app?.stage?.isFrozen = true
        defer { app?.stage?.isFrozen = false }
        _ = try await tell("shoot", step)
    }
}
#endif
