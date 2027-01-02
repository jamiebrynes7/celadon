@testable import Game
import Testing

/// As web/src/session.test.ts.
@MainActor struct SessionTests {
    private let server = FakeServer(), session: Session

    init() async throws {
        session = Session(server: server)
        try await session.refresh()
    }

    /// The oldest waiting pack.
    private var next: Session.Choice { .waiting(session.home!.waiting[0].id) }
    private func expect(_ waiting: Int, _ halfOpen: [Int], _ place: SourceLocation = #_sourceLocation) {
        #expect(session.home?.waiting.count == waiting, sourceLocation: place)
        #expect(session.home?.halfOpen.map(\.seen) == halfOpen, sourceLocation: place)
    }

    @Test func homeFollowsAnOpeningWithoutAskingTheServer() async throws {
        var opened = try await session.open(next)
        expect(2, [0])
        session.see(&opened, 4)
        expect(2, [4])
        session.finish(&opened)
        expect(2, [])
        try await session.refresh()
        expect(2, [])
    }

    @Test func homeShowsUnsavedProgressUntilTheServerSaysOtherwise() async throws {
        var opened = try await session.open(next)
        server.failsSaves = true
        session.see(&opened, 4)
        session.finish(&opened)
        expect(2, [])
        try await session.refresh()
        expect(2, [0])
    }

    @Test func carryingOnUsesNoWaitingPack() async throws {
        var opened = try await session.open(next)
        session.see(&opened, 3)
        #expect(try await session.open(.halfOpen(opened.id)).seen == 3)
        expect(2, [3])
    }

    @Test(arguments: [true, false]) func carryingOnDoesNotGoBackToACardWhoseSave(hasFailed: Bool) async throws {
        var opened = try await session.open(next)
        session.see(&opened, 4)
        try await session.refresh()
        if hasFailed { server.failsSaves = true } else { server.saves.hold() }
        session.see(&opened, 5)
        #expect(try await session.open(.halfOpen(opened.id)).seen == 5)
        expect(2, [5])
        server.saves.release()
    }

    @Test func theNextSaveCoversOneThatFailed() async throws {
        var opened = try await session.open(next)
        server.failsSaves = true
        session.see(&opened, 5)
        await session.settle()
        #expect(server.halfOpen[0].seen == 0)
        server.failsSaves = false
        session.see(&opened, 6)
        await session.settle()
        #expect(server.halfOpen[0].seen == 6)
    }

    @Test func unsavedProgressIsSentAgainWhenThePackIsTakenUp() async throws {
        var opened = try await session.open(next)
        server.failsSaves = true
        session.see(&opened, 5)
        await session.settle()
        server.failsSaves = false
        _ = try await session.open(.halfOpen(opened.id))
        try await session.refresh()
        expect(2, [5])
    }

    @Test func homeHasTheCoinsOfDuplicatesOnceTheirPackIsFinishedAndOnlyOnce() async throws {
        var opened = try await session.open(next)
        session.see(&opened, 11)
        _ = try await session.open(.halfOpen(opened.id))
        #expect(session.home?.coins == 600)
        session.finish(&opened)
        session.finish(&opened)
        #expect(session.home?.coins == 620)
        try await session.refresh()
        #expect(session.home?.coins == 620)
    }

    @Test func coinsOfAPackWhoseFinishWasLostComeOnceItIsFinishedAgain() async throws {
        var opened = try await session.open(next)
        server.failsSaves = true
        session.finish(&opened)
        try await session.refresh()
        #expect(session.home?.coins == 600)
        server.failsSaves = false
        var again = try await session.open(.halfOpen(opened.id))
        session.finish(&again)
        try await session.refresh()
        #expect(session.home?.coins == 620)
    }

    @Test func afterAFailureTheSamePackIsAskedForAgain() async throws {
        server.trouble = [.lostBefore, .lostAfter]
        let choice = next
        await #expect(throws: Broken.self) { try await session.open(choice) }
        try await session.refresh()
        expect(3, [])
        #expect(session.trouble == "The pack didn’t open. Try it again")
        await #expect(throws: Broken.self) { try await session.open(choice) }
        _ = try await session.open(next)
        expect(2, [0])
        #expect(server.waiting.map(\.id) == [2, 3])
        #expect(session.trouble == nil)
    }

    @Test func aPackThatTurnsOutToBeOpenIsNotAskedForAgain() async throws {
        server.trouble = [.lostAfter]
        let choice = next
        await #expect(throws: Broken.self) { try await session.open(choice) }
        try await session.refresh()
        expect(2, [0])
        #expect(session.trouble == nil)
        _ = try await session.open(next)
        expect(1, [0, 0])
    }

    @Test func anAnswerFromBeforeAnOpeningIsDropped() async throws {
        server.answers.hold()
        let late = Task { try await session.refresh() }
        while !server.answers.isInUse { await Task.yield() }
        var opened = try await session.open(next)
        session.see(&opened, 2)
        server.answers.release()
        #expect(try await late.value == false)
        expect(2, [2])
    }

    @Test func aPackThatAnotherDeviceLeftHalfwayIsCarriedOnWith() async throws {
        let choice = next
        var before = try #require(session.home)
        _ = try await session.open(choice)
        server.halfOpen[0].seen = 6
        // This device still thinks that the pack is waiting.
        before.halfOpen = []
        let stale = Session(server: server, home: before)
        #expect(try await stale.open(choice).seen == 6)
        #expect(stale.home?.waiting.map(\.id) == [2, 3])
    }

    @Test func aPackThatAnotherDeviceFinishedIsToldFromAFailure() async throws {
        server.waiting.removeFirst()
        server.finished = [1]
        let choice = next
        await #expect(throws: FinishedError.self) { try await session.open(choice) }
        #expect(session.trouble?.contains("another device") == true)
        expect(2, [])
        #expect(session.home?.coins == 620)
        server.trouble = [.lostBefore]
        let other = next
        await #expect(throws: Broken.self) { try await session.open(other) }
        #expect(session.trouble?.contains("again") == true)
    }

    @Test func itIsSavingForAsLongAsAnythingIsOnItsWay() async throws {
        #expect(!session.isSaving)
        var opened = try await session.open(next)
        #expect(!session.isSaving)
        server.saves.hold()
        session.see(&opened, 4)
        #expect(session.isSaving)
        server.saves.release()
        await session.settle()
        #expect(!session.isSaving)
    }

    // MARK: Purchases

    private var front: FrontPack {
        let store = session.home!.store
        return FrontPack(set: store.lanes[0].set, wrapper: store.lanes[0].wrapper!, purchase: store.nextPurchase)
    }
    @discardableResult private func take(_ payment: Payment = .ticket) async -> Bool { await session.take(front, with: payment) }

    @Test func thePackInFrontWaitsRightAfterItIsTakenAndIsPaidFor() async throws {
        for (payment, tickets, coins) in [(Payment.ticket, 4, 600), (.coins, 4, 540)] {
            let wrapper = front.wrapper
            #expect(await take(payment))
            #expect(session.home?.waiting.last?.wrapper == wrapper)
            #expect(session.home?.tickets == tickets && session.home?.coins == coins)
            // Only the server knows what comes to the front.
            #expect(session.home?.store.lanes == [Lane(set: server.lanes[0].set, lastPurchase: server.taken.count)])
            var before = try #require(session.home)
            try await session.refresh()
            before.store.lanes = server.lanes
            #expect(session.home == before)
        }
    }

    @Test func aDoublePressTakesOnePack() async throws {
        server.sales.hold()
        let pack = front, both = [Task { await session.take(pack, with: .ticket) }, Task { await session.take(pack, with: .ticket) }]
        while !server.sales.isInUse { await Task.yield() }
        server.sales.release()
        let first = await both[0].value, second = await both[1].value
        #expect(first && !second)
        #expect(server.purchases == [1])
    }

    @Test func tryingAgainAfterAFailureTakesNoSecondPack() async throws {
        server.trouble = [.lostBefore, .lostAfter]
        let pack = front
        for isTaken in [false, false, true] {
            #expect(await session.take(pack, with: .ticket) == isTaken)
            #expect((session.trouble == nil) == isTaken)
        }
        #expect(server.purchases == [1, 1, 1] && server.taken.count == 1 && server.tickets == 4 && session.home?.tickets == 4)
    }

    @Test func aPurchaseWhoseAnswerWasLostIsSaidToHaveWorkedOnceHomeShowsIt() async throws {
        server.trouble = [.lostBefore]
        await take()
        try await session.refresh()
        #expect(session.trouble == "That didn’t work. Try it again")
        server.trouble = [.lostAfter]
        await take()
        try await session.refresh()
        #expect(session.trouble == "It worked after all. The pack is under Packs")
        #expect(server.taken.count == 1 && session.home?.waiting.count == 4)
    }

    @Test func aPurchaseThatNeverArrivedIsNotSaidToHaveWorkedBecauseAnOlderPackIsBack() async throws {
        var opened = try await session.open(next)
        server.failsSaves = true
        session.finish(&opened)
        server.trouble = [.lostBefore]
        await take()
        try await session.refresh()
        expect(2, [0])
        #expect(session.trouble == "That didn’t work. Try it again")
    }

    // r[verify store.app.same-pack]
    @Test func thePackOnScreenIsTheOneThatIsBoughtAlthoughHomeKnowsOfANewerOne() async throws {
        let shown = front
        // Another device takes it, and the store hasn't shown the next one yet.
        server.sell()
        try await session.refresh()
        #expect(front.wrapper != shown.wrapper)
        #expect(await session.take(shown, with: .ticket))
        #expect(server.taken.count == 1 && server.tickets == 4 && session.home?.tickets == 4)
        #expect(session.home?.waiting.map(\.id) == [1, 2, 3, 101])
    }

    @Test func tryingAgainAfterALostAnswerPaysOnceAlthoughHomeKnowsThatItWorked() async throws {
        let shown = front
        server.trouble = [.lostAfter]
        #expect(await !session.take(shown, with: .ticket))
        try await session.refresh()
        #expect(await session.take(shown, with: .ticket))
        #expect(server.taken.count == 1 && session.home?.tickets == 4 && session.home?.waiting.count == 4)
    }

    @Test func aPackThatAnotherDeviceTookIsToldFromAFailure() async throws {
        server.taken = [WaitingPack(id: 9, set: .init(id: "jungle", name: "Jungle"), wrapper: design("a"))]
        #expect(await !take())
        #expect(session.trouble == "The store changed on another device. Try it again")
        server.tickets = 0
        try await session.refresh()
        #expect(session.trouble == "The store changed on another device")
        server.tickets = 5
        try await session.refresh()
        #expect(await take())
        #expect(session.trouble == nil)
    }

    @Test(arguments: [Payment.ticket, .coins]) func withoutEnoughNothingIsAskedForAndAPurchaseThatFailedForThatIsNoTrouble(payment: Payment) async throws {
        server.trouble = [.lostBefore]
        await take(payment)
        if payment == .ticket { server.tickets = 0 } else { server.balance = 59 }
        try await session.refresh()
        #expect(session.trouble == nil)
        #expect(!session.canPay(payment) && session.canPay(payment == .ticket ? .coins : .ticket))
        #expect(await !take(payment))
        #expect(server.taken.isEmpty && server.purchases == [1])
    }

    @Test func onlyWhatThePlayerTriedLastCanBeTrouble() async throws {
        server.trouble = [.lostBefore, .lostBefore, .lostBefore]
        await #expect(throws: Broken.self) { try await session.open(next) }
        #expect(session.trouble?.contains("didn’t open") == true)
        await take()
        #expect(session.trouble?.contains("didn’t work") == true)
        await #expect(throws: Broken.self) { try await session.open(next) }
        #expect(session.trouble?.contains("didn’t open") == true)
        #expect(await take())
        #expect(session.trouble == nil)
    }

    // r[verify store.app.unsaved-coins]
    @Test func aPurchaseWaitsUntilTheCoinsItNeedsAreSaved() async throws {
        server.balance = 50
        try await session.refresh()
        var opened = try await session.open(next)
        server.saves.hold()
        session.finish(&opened)
        #expect(session.canPay(.coins))
        let taking = Task { await take(.coins) }
        while !server.saves.isInUse { await Task.yield() }
        for _ in 0 ..< 20 { await Task.yield() }
        #expect(server.purchases.isEmpty && session.isSaving)
        server.saves.release()
        #expect(await taking.value)
        #expect(server.taken.count == 1 && !session.isSaving)
    }

    // r[verify store.app.unsaved-coins]
    @Test func aPurchaseGoesAheadOnceTheFinishedPackCouldNotBeSaved() async throws {
        var opened = try await session.open(next)
        server.saves.hold()
        session.finish(&opened)
        let taking = Task { await take() }
        while !server.saves.isInUse { await Task.yield() }
        for _ in 0 ..< 20 { await Task.yield() }
        #expect(server.purchases.isEmpty)
        server.failsSaves = true
        server.saves.release()
        #expect(await taking.value)
        #expect(server.halfOpen.count == 1 && server.taken.count == 1)
    }

    @Test func anAnswerFromBeforeAPurchaseDoesNotUndoIt() async throws {
        server.answers.hold()
        let late = Task { try await session.refresh() }
        while !server.answers.isInUse { await Task.yield() }
        #expect(await take())
        server.answers.release()
        #expect(try await late.value == false)
        #expect(session.home?.waiting.count == 4 && session.home?.tickets == 4)
    }
}
