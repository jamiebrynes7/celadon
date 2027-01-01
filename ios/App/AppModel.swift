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
    /// Those of the server that the app is connected to.
    private(set) var notifications: ServerNotifications?
    /// One for each server since the start, so that what the app last asked of it counts.
    @ObservationIgnored private var queues: [ServerAddress: Queue] = [:]
    /// A notification started the app, and leads to the store once there is one.
    @ObservationIgnored private var leadsToStore = false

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
        Notifications.shared.onVisitStore = { [weak self] in self?.visitStore() }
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
        let server = RemoteServer(address)
        play(on: server, home: nil)
        hearFrom(server)
    }

    /// Has the switch for notifications be about this server.
    private func hearFrom(_ server: RemoteServer) {
        if let before = notifications { Task { await before.leave() } }
        let queue = queues[server.address] ?? Queue()
        queues[server.address] = queue
        let notifications = ServerNotifications(server: server, wish: folder.wish(of: server.address), phone: Notifications.shared, queue: queue)
        self.notifications = notifications
        Task { await notifications.look() }
    }

    private func play(on server: RemoteServer, home: HomeInfo?) {
        self.server = server
        stage = nil
        do {
            stage = try Stage(server: server, home: home, arrivals: folder.arrivals(of: server.address), lastPages: folder.lastPages(of: server.address), pictures: folder.pictures(of: server), renderer: Renderer(), motion: motion, haptics: haptics, isTilting: settings.isTilting, seed: seed)
            hasNoRenderer = false
        } catch { hasNoRenderer = true }
        if leadsToStore { visitStore() }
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
                hearFrom(server)
                isShowingSettings = false
            }
            keepAddress()
        } catch let problem as ConnectionProblem { refusal = problem.words } catch { refusal = "This phone couldn’t remember the address. Is it out of room?" }
    }

    #if targetEnvironment(simulator) || DIRECTED
    /// Has a scene decide when the app stops opening, and what iOS says.
    func replaceReminder(_ expiry: Expiry, _ notifier: any Notifier) { reminder = Reminder(expiry: expiry, settings: settings, notifier: notifier) }
    /// Has a scene decide what the server sends, and what iOS says.
    func replaceNotifications(_ server: any NotificationServer, _ phone: any PushPhone) { notifications = ServerNotifications(server: server, wish: KeptWish(), phone: phone) }
    #endif

    // MARK: The settings

    func showSettings() {
        guard let stage, stage.game.cover() else { return }
        settingsPath = []
        isShowingSettings = true
        // The server may have been out of reach before.
        Task { await notifications?.look() }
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

    /// The player tapped a notification of the server.
    func visitStore() {
        guard let game = stage?.game else { return leadsToStore = true }
        leadsToStore = false
        guard game.visitStore() else { return }
        isAsking = false
        isShowingSettings = false
    }

    /// The app is on screen again, or for the first time. The player may have been in iOS's settings.
    func comeBack() {
        Task { await reminder.refresh() }
        Task { await notifications?.look() }
    }

    /// The app is out of sight.
    func leave() {
        notifications?.hide()
        finishSaving()
    }

    /// iOS stops the app soon after it left the screen. What the player did last gets the time to reach the server.
    private func finishSaving() {
        // Also those of a server that the player has just left.
        let game = stage?.game, busy = queues.values.filter(\.isBusy)
        guard game?.isSaving == true || !busy.isEmpty else { return }
        var task = UIBackgroundTaskIdentifier.invalid
        let saving = Task {
            await game?.finishSaving()
            for queue in busy { await queue.run {} }
        }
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
