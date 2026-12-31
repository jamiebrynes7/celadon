import Client
import Game
import Observation
import Rendering
import UIKit

enum AppTab: Hashable { case collection, packs, store }

/// Which screen is there, and what leads from one to the next.
@Observable
final class AppModel {
    private(set) var packs: PacksModel?
    private(set) var tab = AppTab.packs
    /// Goes up when the player can't leave the tab, so that the bar shows the right one again.
    private(set) var refusals = 0
    /// This phone couldn't get ready to draw.
    private(set) var hasNoRenderer = false

    /// The address is asked for: at the first start, or because the player wants another one.
    private(set) var isAsking = false
    var typed = ""
    private(set) var isLooking = false
    /// Why the address that was typed can't be used.
    private(set) var refusal: String?

    @ObservationIgnored private var server: RemoteServer?
    @ObservationIgnored private var folder = ServerFolder.usual
    @ObservationIgnored private let motion = MotionSensor()
    @ObservationIgnored private let haptics = Haptics()
    /// Decides how sparks fly, and nothing else.
    @ObservationIgnored private var seed = UInt64.random(in: 0 ... .max)

    func start() async {
        #if targetEnvironment(simulator)
        if let director = Director.fromEnvironment {
            folder = ServerFolder(URL.temporaryDirectory.appending(path: "Scene"))
            try? folder.forget()
            seed = 1
            isAsking = true
            return await director.play(self)
        }
        #endif
        guard let address = folder.address else { return isAsking = true }
        play(on: RemoteServer(address), home: nil)
    }

    private func play(on server: RemoteServer, home: HomeInfo?) {
        self.server = server
        packs = nil
        tab = .packs
        let session = Session(server: server, home: home)
        do {
            packs = try PacksModel(server: server, session: session, pictures: folder.pictures(of: server), renderer: Renderer(), motion: motion, haptics: haptics, seed: seed)
            hasNoRenderer = false
        } catch { hasNoRenderer = true }
    }

    /// For when the phone couldn't get ready to draw.
    func tryAgain() { if let server { play(on: server, home: nil) } }

    // MARK: The tabs

    func turn(to tab: AppTab) {
        guard tab != self.tab else { return }
        // Only the packs' tab has something that the player may be in the middle of.
        if self.tab == .packs, let packs, !packs.makeWay() { return refusals += 1 }
        self.tab = tab
    }

    // MARK: The server

    func askForAddress() {
        if let packs, !packs.makeWay() { return }
        typed = server?.address.url.absoluteString ?? ""
        refusal = nil
        isAsking = true
    }

    /// There is a server to go back to.
    var hasServer: Bool { server != nil }
    func keepAddress() { isAsking = false }

    /// Looks for a server at the address that was typed, and stays with it if there is one.
    func connect() async {
        guard !isLooking else { return }
        isLooking = true
        refusal = nil
        defer { isLooking = false }
        do {
            let (server, home) = try await RemoteServer.find(typed)
            // The session of the same server may know of cards that it couldn't save yet.
            if server.address != self.server?.address {
                try folder.remember(server.address)
                play(on: server, home: home)
            }
            isAsking = false
        } catch let problem as ConnectionProblem { refusal = problem.words } catch { refusal = "This phone couldn’t remember the address. Is it out of room?" }
    }

    // MARK: The phone

    /// iOS stops the app soon after it left the screen. What the player did last gets the time to reach the server.
    func finishSaving() {
        guard let session = packs?.session, session.isSaving else { return }
        var task = UIBackgroundTaskIdentifier.invalid
        func end() {
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        task = UIApplication.shared.beginBackgroundTask { end() }
        Task {
            // An opening on its way may lead to a save.
            while session.isSaving, task != .invalid {
                await session.settle()
                try? await Task.sleep(for: .milliseconds(100))
            }
            end()
        }
    }
}
