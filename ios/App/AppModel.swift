import Client
import Drawing
import Game
import Observation
import Rendering
import UIKit

/// A server, and all that the app has of it.
@Observable
final class Connection {
    let server: RemoteServer, session: Session, pictures: Pictures
    /// Why the last question about home had no answer.
    private(set) var problem: String?

    init(server: RemoteServer, home: HomeInfo?, pictures: Pictures) {
        self.server = server
        self.pictures = pictures
        session = Session(server: server, home: home)
    }

    func refresh() async {
        do {
            try await session.refresh()
            problem = nil
        } catch is CancellationError {} catch let error as URLError where error.code == .cancelled {} catch { problem = server.problem(error).words }
    }
}

/// Which screen is there, and what leads from one to the next.
@Observable
final class AppModel {
    private(set) var connection: Connection?
    private(set) var opening: OpeningModel?
    /// The pack that is about to open, by its ID.
    private(set) var upcoming: Int?
    /// Why this phone couldn't draw a pack.
    private(set) var trouble: String?

    /// The address is asked for: at the first start, or because the player wants another one.
    private(set) var isAsking = false
    var typed = ""
    private(set) var isLooking = false
    /// Why the address that was typed can't be used.
    private(set) var refusal: String?

    @ObservationIgnored private var folder = ServerFolder.usual
    @ObservationIgnored private var renderer: Renderer?
    /// The cards' pictures of the pack that is open.
    @ObservationIgnored private var loading: Task<Set<Art>, Never>?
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
        let server = RemoteServer(address)
        connection = Connection(server: server, home: nil, pictures: folder.pictures(of: server))
    }

    // MARK: The server

    func askForAddress() {
        typed = connection?.server.address.url.absoluteString ?? ""
        refusal = nil
        isAsking = true
    }

    func keepAddress() { isAsking = false }

    /// Looks for a server at the address that was typed, and stays with it if there is one.
    func connect() async {
        // A pack that is about to open belongs to the server that is there now.
        guard !isLooking, upcoming == nil else { return }
        isLooking = true
        refusal = nil
        defer { isLooking = false }
        do {
            let (server, home) = try await RemoteServer.find(typed)
            // The session of the same server may know of cards that it couldn't save yet.
            if server.address != connection?.server.address {
                try folder.remember(server.address)
                connection = Connection(server: server, home: home, pictures: folder.pictures(of: server))
            }
            isAsking = false
        } catch let problem as ConnectionProblem { refusal = problem.words } catch { refusal = "This phone couldn’t remember the address. Is it out of room?" }
    }

    // MARK: Opening packs

    func open(_ choice: Session.Choice) async {
        guard let connection, !isAsking, upcoming == nil, opening == nil else { return }
        upcoming = choice.pack
        defer { upcoming = nil }
        trouble = nil
        guard let renderer = try? prepare() else { return trouble = "This phone couldn’t get ready to draw the pack. Try it again" }
        // What went wrong is session.trouble.
        guard let opened = try? await connection.session.open(choice) else { return await connection.refresh() }
        let wrapper = Opening.wrapperArt(of: opened), cards = Opening.cardArt(of: opened)
        renderer.textures.drop(allBut: Set(wrapper + cards))
        let pictures = connection.pictures, textures = renderer.textures
        loading = Task { await load(cards, from: pictures, into: textures) }
        let missing = await load(wrapper, from: pictures, into: textures)
        seed &+= 1
        let model = OpeningModel(opened, missing: missing, session: connection.session, renderer: renderer, motion: motion, haptics: haptics, seed: seed)
        opening = model
        Task { [loading] in if let missing = await loading?.value { model.load(without: missing) } }
    }

    /// Back to the packs. An opening that isn't over can be carried on with.
    func close() {
        opening = nil
        loading?.cancel()
        loading = nil
    }

    private func prepare() throws -> Renderer {
        if let renderer { return renderer }
        let new = try Renderer()
        renderer = new
        return new
    }

    // MARK: The phone

    /// The app is in front again.
    func wake() { haptics.prepare() }

    /// iOS stops the app soon after it left the screen. What the player did last gets the time to reach the server.
    func finishSaving() {
        guard let session = connection?.session, session.isSaving else { return }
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

/// Hands pictures to the renderer. Returns those that couldn't be had: the game goes on without them.
@concurrent private func load(_ arts: [Art], from pictures: Pictures, into textures: Textures) async -> Set<Art> {
    await withTaskGroup(of: Art?.self) { group in
        for art in arts {
            guard let path = art.path, !textures.has(art) else { continue }
            group.addTask {
                do {
                    let file = try await pictures.file(path)
                    // The pack may be closed by now, and its textures dropped.
                    try Task.checkCancellation()
                    try textures.keep(file, as: art)
                    return nil
                } catch { return art }
            }
        }
        return await group.reduce(into: []) { missing, art in if let art { missing.insert(art) } }
    }
}
