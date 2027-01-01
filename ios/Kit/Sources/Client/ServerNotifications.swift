import Foundation
import Game
import Observation
import Phone

/// What iOS does for the server's notifications.
@MainActor public protocol PushPhone: Permission {
    /// Asks Apple's push service for this phone, which it answers anew at every start. Takes a while at most.
    func register() async throws -> PushDevice
}

/// What the server does for them. RemoteServer has the real ones.
public protocol NotificationServer: Sendable {
    /// Whether it sends any to the app.
    func sendsToApp() async throws -> Bool
    func save(_ device: PushDevice) async throws
    func remove(_ device: PushDevice) async throws
    func test(_ device: PushDevice) async throws -> TestOutcome
}

/// What the player wants of a server.
public enum Wish: String, Codable, Sendable {
    case off, on
    /// Off, but the server may not know it yet.
    case leaving
}

/// The wish, and how the phone remembers it.
public struct KeptWish {
    public private(set) var wish: Wish
    private let write: (Wish) throws -> Void

    public init(_ wish: Wish = .off, keep: @escaping (Wish) throws -> Void = { _ in }) {
        self.wish = wish
        write = keep
    }

    mutating func keep(_ wish: Wish) throws {
        if wish != self.wish { try write(wish) }
        self.wish = wish
    }
}

/// Whether one server tells this phone about tickets and coins: the player's switch, and the test (web/src/notifications.ts). Each
/// server has its own, as the switch belongs to it.
@MainActor @Observable
public final class ServerNotifications {
    /// How the button for a test looks, and the line under it.
    public struct TestView: Equatable, Sendable { public let isShown: Bool, isEnabled: Bool, words: String }
    /// A test message. hasLeft is whether the app was out of sight since, which may cut its connection.
    private struct Test { var id: Int, isUnderway = true, hasLeft = false, words: String? = "Close Celadon now. It comes in 10 seconds" }

    private enum Answer { case none, outOfReach, sends(Bool) }
    /// Whether the server sends any to the app. Once it has answered, that stays what is known while it is out of reach.
    private var answer = Answer.none
    private var sends: Bool? { if case let .sends(sends) = answer { sends } else { nil } }
    /// Nil if the player wasn't asked yet, and before the first look.
    private var isAllowed: Bool?
    private var kept: KeptWish
    /// What the server surely has of this phone.
    private var saved: PushDevice?
    /// What it may have: all that it was given since the app started, until it has surely removed them.
    @ObservationIgnored private var given: [PushDevice] = []
    /// What the player wants, until that has worked or failed.
    private var wanted: Bool?
    private var trouble: String?
    /// The last one, as long as the switch stays on.
    private var lastTest: Test?
    /// How often the switch was turned, and how many tests there were.
    @ObservationIgnored private var turns = 0
    @ObservationIgnored private var tests = 0
    /// The app has another server now.
    @ObservationIgnored private var isOver = false
    private let server: any NotificationServer, phone: any PushPhone, queue: Queue

    /// queue is shared by all that are about the same server, one after the other, or a late farewell would undo a new wish.
    public init(server: any NotificationServer, wish: KeptWish, phone: any PushPhone, queue: Queue = Queue()) {
        self.server = server
        kept = wish
        self.phone = phone
        self.queue = queue
    }

    // MARK: For the settings page

    /// How the switch stands: what the player wants, as far as the server and the phone let it come.
    public var isOn: Bool { sends != false && (wanted ?? (kept.wish == .on && isAllowed == true)) }
    /// Off is also possible while the server is out of reach. It hears of it later.
    public var isEnabled: Bool { sends ?? isOn }
    /// Only iOS's own settings can change that.
    public var isDeclined: Bool { sends != false && isAllowed == false }

    /// Why the switch can't do what the player wants, or nil if all is well.
    public var words: String? {
        if sends == false { return "This server sends none to the app" }
        if isDeclined { return "Your phone doesn’t let Celadon send notifications" }
        if let trouble { return trouble }
        return switch answer {
        case .none: "Checking with the server"
        case .outOfReach: "Can’t reach the server"
        case .sends: nil
        }
    }

    public var testView: TestView {
        // Only a phone that the server knows can be tested.
        TestView(isShown: isOn && saved != nil && wanted == nil, isEnabled: lastTest?.isUnderway != true, words: lastTest?.words ?? "See if they reach this phone")
    }

    // MARK: What happens

    /// For every start, and for when the player comes back, as they may have been in iOS's settings. The server hears of the phone
    /// again, as it may have lost it and as Apple may know the phone by another token, or what it couldn't be told before.
    public func look() async {
        await inTurn { [self] in
            isAllowed = await phone.isAllowed()
            do { answer = .sends(try await server.sendsToApp()) } catch {
                if sends == nil { answer = .outOfReach }
                return
            }
            guard sends == true else { return }
            switch kept.wish {
            case .on: if isAllowed == true { await save() }
            case .leaving: await remove()
            case .off: break
            }
        }
    }

    /// The player turns the switch. iOS asks them the first time.
    public func turn(_ isOn: Bool) async {
        turns += 1
        let turn = turns
        wanted = isOn
        lastTest = nil
        await inTurn { [self] in
            trouble = nil
            if isOn { await start() } else { await stop() }
            if turn == turns { wanted = nil }
        }
    }

    private func start() async {
        isAllowed = await phone.isAllowed()
        if isAllowed == nil { isAllowed = await phone.ask() }
        guard isAllowed == true else { return }
        // First, so that the next start goes on with it if this one is cut short.
        do { try kept.keep(.on) } catch { return trouble = ServerNotifications.forgetful }
        await save()
    }

    private func stop() async {
        guard kept.wish != .off else { return }
        do { try kept.keep(.leaving) } catch { return trouble = ServerNotifications.forgetful }
        await remove()
    }

    private static let forgetful = "This phone couldn’t remember that. Is it out of room?"

    private func save() async {
        let device: PushDevice
        do { device = try await phone.register() } catch {
            // The one that the server has still gets them.
            if saved == nil { trouble = "Apple gave this phone no address. Celadon tries again when you next open it" }
            return
        }
        if !given.contains(device) { given.append(device) }
        do {
            try await server.save(device)
            saved = device
            trouble = nil
        } catch {
            guard device != saved else { return }
            saved = nil
            trouble = "The server couldn’t save that. Celadon tries again when you next open it"
        }
    }

    private func remove() async {
        do {
            try await removeAll()
            try kept.keep(.off)
            trouble = nil
        } catch { trouble = "The server doesn’t know yet, so some may still come. Celadon tells it when you next open it" }
    }

    private func removeAll() async throws {
        // Without an answer, it may be gone or not.
        saved = nil
        // The server may have it from an earlier start.
        if given.isEmpty { given = [try await phone.register()] }
        // One that fails doesn't stop the others, as an app that leaves asks only once.
        // The newest comes first: it is the one that works.
        var failure: (any Error)?
        for device in given.reversed() {
            do {
                try await server.remove(device)
                given.removeAll { $0 == device }
            } catch { failure = failure ?? error }
        }
        if let failure { throw failure }
    }

    /// The app has another server now, so this one is asked to forget the phone. If it can't be reached, that is all.
    public func leave() async {
        isOver = true
        await queue.run { [self] in
            if kept.wish != .off { try? await removeAll() }
        }
    }

    private func inTurn(_ work: @escaping () async -> Void) async {
        await queue.run { [self] in if !isOver { await work() } }
    }

    /// The player wants a test message.
    public func test() async {
        guard let device = saved, testView.isShown, testView.isEnabled else { return }
        tests += 1
        let id = tests
        lastTest = Test(id: id)
        let words: String?
        do {
            let outcome = try await server.test(device)
            words = outcome.isTaken ? "The push service took it. The rest is up to your phone" : "The push service didn’t take it\(outcome.reason.map { ": \($0)" } ?? "")"
        } catch { words = whyNoTest(error) }
        // The player may have turned the switch since.
        guard lastTest?.id == id else { return }
        lastTest?.isUnderway = false
        lastTest?.words = words
    }

    /// Nil if nothing went wrong.
    private func whyNoTest(_ error: any Error) -> String? {
        guard case let ServerError.refused(_, code) = error else {
            // Closing the app cuts the connection, and the server sends the test all the same.
            return lastTest?.hasLeft == true ? nil : "Can’t reach the server"
        }
        return switch code {
        case "test_underway": "One is already on its way"
        case "not_subscribed": "The server doesn’t know this phone. Turn them off and on again"
        case "no_answer": "The push service didn’t answer. Try it again"
        default: "That didn’t work. Try it again"
        }
    }

    /// The app is out of sight.
    public func hide() { lastTest?.hasLeft = true }
}
