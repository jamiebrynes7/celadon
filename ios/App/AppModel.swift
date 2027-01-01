import Client
import Game
import Observation
import Phone
import Rendering
import UIKit

/// Which screen is there, and what leads from one to the next.
@Observable
final class AppModel {
    private(set) var stage: Stage?
    /// This phone couldn't get ready to draw.
    private(set) var hasNoRenderer = false

    /// The address is asked for: at the first start, or because the player wants another one.
    private(set) var isAsking = false
    var typed = ""
    private(set) var isLooking = false
    /// Why the address that was typed can't be used.
    private(set) var refusal: String?

    private(set) var isShowingSettings = false
    /// What was opened from the settings, by the player or a scene.
    var settingsPath: [SettingsView.Page] = []
    private var settings: PhoneSettings
    private(set) var reminder: Reminder

    private var server: RemoteServer?
    @ObservationIgnored private var folder = ServerFolder.usual
    @ObservationIgnored private let motion = MotionSensor()
    @ObservationIgnored private let haptics = Haptics()
    /// Decides how sparks fly, and nothing else.
    @ObservationIgnored private var seed = UInt64.random(in: 0 ... .max)

    init() {
        let settings = PhoneSettings()
        self.settings = settings
        reminder = Reminder(expiry: .ofThisApp(), settings: settings, notifier: Notifications.shared)
    }

    func start() async {
        #if targetEnvironment(simulator) || DIRECTED
        if let director = Director.fromEnvironment {
            folder = ServerFolder(URL.temporaryDirectory.appending(path: "Scene"))
            try? folder.forget()
            settings = director.newSettings()
            reminder = director.newReminder(settings)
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
        stage = nil
        do {
            stage = try Stage(server: server, home: home, arrivals: folder.arrivals(of: server.address), lastPages: folder.lastPages(of: server.address), pictures: folder.pictures(of: server), renderer: Renderer(), motion: motion, haptics: haptics, isTilting: settings.isTilting, seed: seed)
            hasNoRenderer = false
        } catch { hasNoRenderer = true }
    }

    /// For when the phone couldn't get ready to draw.
    func tryAgain() { if let server { play(on: server, home: nil) } }

    // MARK: The server

    func askForAddress() {
        if !isShowingSettings, let stage, !stage.game.cover() { return }
        typed = address ?? ""
        refusal = nil
        isAsking = true
    }

    /// The server to go back to.
    var address: String? { server?.address.url.absoluteString }
    func keepAddress() {
        isAsking = false
        if !isShowingSettings { stage?.game.uncover() }
    }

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
                isShowingSettings = false
            }
            keepAddress()
        } catch let problem as ConnectionProblem { refusal = problem.words } catch { refusal = "This phone couldn’t remember the address. Is it out of room?" }
    }

    #if targetEnvironment(simulator) || DIRECTED
    /// Has a scene decide when the app stops opening, and what iOS says.
    func replaceReminder(_ expiry: Expiry, _ notifier: any Notifier) { reminder = Reminder(expiry: expiry, settings: settings, notifier: notifier) }
    #endif

    // MARK: The settings

    func showSettings() {
        guard let stage, stage.game.cover() else { return }
        settingsPath = []
        isShowingSettings = true
    }
    func closeSettings() {
        guard isShowingSettings else { return }
        isShowingSettings = false
        stage?.game.uncover()
    }

    /// Whether everything follows the phone.
    var isTilting: Bool { settings.isTilting }
    func tilt(_ isOn: Bool) {
        settings.isTilting = isOn
        stage?.game.isTilting = isOn
    }

    // MARK: The phone

    /// iOS stops the app soon after it left the screen. What the player did last gets the time to reach the server.
    func finishSaving() {
        guard let game = stage?.game, game.isSaving else { return }
        var task = UIBackgroundTaskIdentifier.invalid
        let saving = Task { await game.finishSaving() }
        func end() {
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        task = UIApplication.shared.beginBackgroundTask {
            saving.cancel()
            end()
        }
        Task {
            await saving.value
            if task != .invalid { end() }
        }
    }
}
