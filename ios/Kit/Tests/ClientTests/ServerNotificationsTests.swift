@testable import Client
import Foundation
import Game
import Phone
import Testing

/// iOS and Apple, as far as the switch knows them.
@MainActor private final class FakePhone: PushPhone {
    var allowed: Bool?, answer = true, hasNoAddress = false
    var token: UInt8 = 1
    private(set) var asked = 0, registered = 0

    func isAllowed() async -> Bool? { allowed }
    func ask() async -> Bool {
        asked += 1
        allowed = answer
        return answer
    }
    func register() async throws -> PushDevice {
        registered += 1
        if hasNoAddress { throw CancellationError() }
        return PushDevice(token: Data([token]), environment: .sandbox)
    }
}

@MainActor private final class FakeServer: NotificationServer {
    var sends = true, isOutOfReach = false
    /// Why it refuses to save or to test.
    var refusal: String?
    var outcome = TestOutcome(isTaken: true)
    private(set) var devices: Set<String> = [], asked: [String] = []
    /// The token that it fails to remove.
    var stuck: String?
    /// It does what it is asked to, but the answer is lost.
    var losesAnswers = false
    /// Requests wait for as long as this is set.
    var isSlow = false

    private func take(_ what: String) async throws {
        asked.append(what)
        repeat { await Task.yield() } while isSlow
        if isOutOfReach { throw URLError(.cannotConnectToHost) }
        if let refusal, what != "key" { throw ServerError.refused(status: 404, code: refusal) }
    }
    func sendsToApp() async throws -> Bool {
        try await take("key")
        return sends
    }
    func save(_ device: PushDevice) async throws {
        try await take("save \(device.token)")
        devices.insert(device.token)
    }
    func remove(_ device: PushDevice) async throws {
        try await take("remove \(device.token)")
        if device.token == stuck { throw URLError(.timedOut) }
        devices.remove(device.token)
        if losesAnswers { throw URLError(.networkConnectionLost) }
    }
    func test(_ device: PushDevice) async throws -> TestOutcome {
        try await take("test \(device.token)")
        return outcome
    }
    /// What was asked since the last time.
    func news() -> [String] {
        defer { asked = [] }
        return asked
    }
}

@MainActor struct ServerNotificationsTests {
    private final class Memory { var wish = Wish.off, isFull = false }
    private let phone = FakePhone(), server = FakeServer(), memory = Memory(), queue = Queue()

    private func new(_ server: FakeServer? = nil) -> ServerNotifications {
        ServerNotifications(server: server ?? self.server, wish: KeptWish(memory.wish) { [memory] in
            if memory.isFull { throw CancellationError() }
            memory.wish = $0
        }, phone: phone, queue: queue)
    }
    /// As after a start of the app.
    private func start() async -> ServerNotifications {
        let app = new()
        await app.look()
        return app
    }
    private func yield() async { for _ in 0 ..< 50 { await Task.yield() } }

    @Test func iOSAsksOnlyOnceThePlayerWantsThem() async {
        let app = await start()
        #expect(!app.isOn && app.isEnabled && app.words == nil && !app.testView.isShown)
        #expect(phone.asked == 0 && phone.registered == 0 && server.news() == ["key"])
        await app.turn(true)
        #expect(app.isOn && phone.asked == 1 && server.devices == ["01"] && app.testView.isShown && !queue.isBusy)
        await app.turn(false)
        #expect(!app.isOn && server.devices.isEmpty && !app.testView.isShown && memory.wish == .off)
    }

    @Test func thePlayerIsNotAskedAgainIfTheyAllowedTheReminder() async {
        phone.allowed = true
        let app = await start()
        #expect(!app.isOn && server.devices.isEmpty, "that says nothing about these")
        await app.turn(true)
        #expect(app.isOn && phone.asked == 0)
    }

    @Test func everyStartTellsTheServerAgain() async {
        await start().turn(true)
        // The server lost it, and Apple has given the phone another token.
        server.sends = true
        phone.token = 2
        _ = server.news()
        let app = await start()
        #expect(app.isOn && server.news() == ["key", "save 02"] && phone.asked == 1)
        // So does coming back to the app.
        await app.look()
        #expect(server.news() == ["key", "save 02"])
    }

    @Test func afterANoThePageSaysWhereToAllowThem() async {
        phone.answer = false
        let app = await start()
        await app.turn(true)
        #expect(!app.isOn && app.isDeclined && app.words == "Your phone doesn’t let Celadon send notifications" && server.devices.isEmpty && memory.wish == .off)
        phone.allowed = true
        await app.look()
        #expect(!app.isDeclined && !app.isOn && app.words == nil)
    }

    @Test func theyAreBackOnceThePhoneLetsThemComeAgain() async {
        let app = await start()
        await app.turn(true)
        phone.allowed = false
        await app.look()
        #expect(!app.isOn && app.isDeclined && !app.testView.isShown)
        phone.allowed = true
        _ = server.news()
        await app.look()
        #expect(app.isOn && server.news() == ["key", "save 01"])
    }

    @Test func aServerThatSendsNoneSaysSo() async {
        server.sends = false
        let app = await start()
        #expect(!app.isOn && !app.isEnabled && !app.isDeclined && app.words == "This server sends none to the app")
        phone.allowed = false
        await app.look()
        #expect(!app.isDeclined, "allowing them would change nothing")
    }

    @Test func whileTheServerIsOutOfReachThePageSaysSo() async {
        #expect(new().words == "Checking with the server" && !new().isEnabled)
        server.isOutOfReach = true
        let app = await start()
        #expect(!app.isEnabled && app.words == "Can’t reach the server")
        server.isOutOfReach = false
        await app.look()
        #expect(app.isEnabled && app.words == nil)
    }

    @Test func whatCouldNotBeSavedIsSavedLater() async {
        let app = await start()
        server.isOutOfReach = true
        await app.turn(true)
        #expect(app.isOn && !app.testView.isShown && app.words == "The server couldn’t save that. Celadon tries again when you next open it")
        server.isOutOfReach = false
        let next = await start()
        #expect(next.isOn && next.words == nil && server.devices == ["01"])
    }

    @Test func withoutAnAddressFromAppleItIsTriedAgain() async {
        let app = await start()
        phone.hasNoAddress = true
        await app.turn(true)
        #expect(app.isOn && app.words == "Apple gave this phone no address. Celadon tries again when you next open it" && server.devices.isEmpty)
        phone.hasNoAddress = false
        await app.look()
        #expect(app.words == nil && server.devices == ["01"])
    }

    @Test func aServerThatMissedTheSwitchGoingOffHearsOfItAtTheNextStart() async {
        let app = await start()
        await app.turn(true)
        server.isOutOfReach = true
        await app.turn(false)
        #expect(!app.isOn && app.words?.hasPrefix("The server doesn’t know yet") == true && server.devices == ["01"])
        #expect(await !start().isOn, "it is still out of reach")
        server.isOutOfReach = false
        let next = await start()
        #expect(!next.isOn && next.words == nil && server.devices.isEmpty && memory.wish == .off)
        _ = server.news()
        _ = await start()
        #expect(server.news() == ["key"])
    }

    @Test func theyCanBeSwitchedOffWhileTheServerIsOutOfReach() async {
        await start().turn(true)
        server.isOutOfReach = true
        let app = await start()
        #expect(app.isOn && app.isEnabled && app.words == "Can’t reach the server")
        await app.turn(false)
        #expect(!app.isOn && memory.wish == .leaving)
    }

    @Test func theLastTurnOfTheSwitchCounts() async {
        let app = await start()
        server.isSlow = true
        let on = Task { await app.turn(true) }
        while !server.asked.contains("save 01") { await Task.yield() }
        let off = Task { await app.turn(false) }
        await yield()
        #expect(!app.isOn && queue.isBusy, "it follows the finger at once")
        server.isSlow = false
        await on.value
        await off.value
        #expect(!app.isOn && server.devices.isEmpty && memory.wish == .off)
        #expect(await !start().isOn)
    }

    @Test func afterALostAnswerAFailedSaveIsNotHidden() async {
        let app = await start()
        await app.turn(true)
        server.losesAnswers = true
        await app.turn(false)
        server.isOutOfReach = true
        await app.turn(true)
        #expect(server.devices.isEmpty && !app.testView.isShown && app.words?.hasPrefix("The server couldn’t save that") == true)
    }

    @Test func aNewTokenThatCouldNotBeSavedIsNotHidden() async {
        let app = await start()
        await app.turn(true)
        phone.token = 2
        server.refusal = "internal"
        await app.look()
        #expect(!app.testView.isShown && app.words?.hasPrefix("The server couldn’t save that") == true)
    }

    @Test func switchingOffRemovesEveryTokenThatTheServerMayHave() async {
        let app = await start()
        await app.turn(true)
        phone.token = 2
        server.refusal = "internal"
        await app.look()
        server.refusal = nil
        await app.turn(false)
        #expect(server.devices.isEmpty && memory.wish == .off && app.words == nil)
    }

    @Test(arguments: ["01", "02"]) func aTokenThatCannotBeRemovedDoesNotKeepTheOther(stuck: String) async {
        let app = await start()
        await app.turn(true)
        phone.token = 2
        await app.look()
        server.stuck = stuck
        await app.leave()
        #expect(server.devices == [stuck])
    }

    @Test(arguments: [true, false]) func aTokenThatIsKnownCanBeRemovedWithoutApple(comesBack: Bool) async {
        let app = await start()
        await app.turn(true)
        server.isOutOfReach = true
        await app.turn(false)
        server.isOutOfReach = false
        phone.hasNoAddress = true
        // To the app, or for another server.
        if comesBack { await app.look() } else { await app.leave() }
        #expect(server.devices.isEmpty)
    }

    @Test func aServerThatHasThePhoneMayMissAReminderOfIt() async {
        let app = await start()
        await app.turn(true)
        server.refusal = "internal"
        await app.look()
        phone.hasNoAddress = true
        await app.look()
        #expect(app.testView.isShown && app.words == nil)
    }

    @Test func aPhoneWithoutRoomSaysSo() async {
        let app = await start()
        memory.isFull = true
        await app.turn(true)
        #expect(!app.isOn && app.words?.contains("out of room") == true && server.devices.isEmpty)
    }

    @Test func withAnotherServerTheOldOneForgetsThePhone() async {
        await start().turn(true)
        // Also if it wasn't told since this start.
        let app = new(), other = FakeServer()
        await app.leave()
        #expect(server.devices.isEmpty && other.asked.isEmpty)
        _ = server.news()
        await app.look()
        await app.turn(true)
        #expect(server.news().isEmpty, "nothing late may undo it")
    }

    @Test func aServerThatNeverHadThePhoneIsNotAskedToForgetIt() async {
        let app = await start()
        _ = server.news()
        await app.leave()
        #expect(server.news().isEmpty && phone.registered == 0)
    }

    @Test func aLateFarewellDoesNotUndoANewWish() async {
        let before = await start()
        await before.turn(true)
        server.isSlow = true
        let farewell = Task { await before.leave() }
        while !server.asked.contains("remove 01") { await Task.yield() }
        #expect(queue.isBusy, "iOS has to let it finish if the app is closed")
        memory.wish = .off
        let after = new(), on = Task { await after.turn(true) }
        await yield()
        server.isSlow = false
        await farewell.value
        await on.value
        #expect(server.devices == ["01"])
    }

    // MARK: The test

    /// With the switch on.
    private func ready() async -> ServerNotifications {
        let app = await start()
        await app.turn(true)
        return app
    }

    @Test func aTestSaysWhatToDoAndWhatBecameOfIt() async {
        let app = await ready()
        #expect(app.testView == .init(isShown: true, isEnabled: true, words: "See if they reach this phone"))
        server.isSlow = true
        let test = Task { await app.test() }
        await yield()
        #expect(app.testView == .init(isShown: true, isEnabled: false, words: "Close Celadon now. It comes in 10 seconds"))
        #expect(!queue.isBusy, "the app may be closed meanwhile")
        await app.test()
        server.isSlow = false
        await test.value
        #expect(server.asked.filter { $0.hasPrefix("test") } == ["test 01"])
        #expect(app.testView == .init(isShown: true, isEnabled: true, words: "The push service took it. The rest is up to your phone"))
    }

    @Test(arguments: [("BadDeviceToken", "The push service didn’t take it: BadDeviceToken"), (nil, "The push service didn’t take it")]) func aRefusedTestSaysWhy(reason: String?, words: String) async {
        let app = await ready()
        server.outcome = TestOutcome(isTaken: false, reason: reason)
        await app.test()
        #expect(app.testView.words == words)
    }

    @Test(arguments: [
        ("test_underway", "One is already on its way"), ("not_subscribed", "The server doesn’t know this phone. Turn them off and on again"),
        ("no_answer", "The push service didn’t answer. Try it again"), ("stopped", "That didn’t work. Try it again"),
    ]) func aTestThatFailsSaysWhy(code: String, words: String) async {
        let app = await ready()
        server.refusal = code
        await app.test()
        #expect(app.testView.words == words && app.testView.isEnabled)
    }

    @Test(arguments: [(true, "See if they reach this phone"), (false, "Can’t reach the server")]) func aConnectionThatIOSCutsIsNoFailure(hasLeft: Bool, words: String) async {
        let app = await ready()
        server.isSlow = true
        let test = Task { await app.test() }
        await yield()
        if hasLeft { app.hide() }
        server.isOutOfReach = true
        server.isSlow = false
        await test.value
        #expect(app.testView.words == words)
    }

    @Test func aTestFromBeforeTheSwitchWasTurnedIsForgotten() async {
        let app = await ready()
        server.isSlow = true
        let test = Task { await app.test() }
        await yield()
        let off = Task { await app.turn(false) }
        await yield()
        let on = Task { await app.turn(true) }
        server.isSlow = false
        await test.value
        await off.value
        await on.value
        #expect(app.testView.words == "See if they reach this phone")
    }
}
