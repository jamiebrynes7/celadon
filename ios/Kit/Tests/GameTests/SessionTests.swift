import Foundation
@testable import Game
import Testing

private let set = SetInfo(id: "base1", name: "Base Set")
private func design(_ id: String) -> WrapperInfo { WrapperInfo(id: id, name: id, tint: "#000000") }
private func pack(_ id: Int) -> WaitingPack { WaitingPack(id: id, set: set, wrapper: design("charizard")) }

private struct Broken: Error {}

/// A gate that is open until it is held.
@MainActor private final class Gate {
    private var waiting: [CheckedContinuation<Void, Never>] = [], isHeld = false
    var isInUse: Bool { !waiting.isEmpty }
    func hold() { isHeld = true }
    func release() {
        isHeld = false
        waiting.forEach { $0.resume() }
        waiting = []
    }
    func pass() async {
        if isHeld { await withCheckedContinuation { waiting.append($0) } }
    }
}

/// A server whose answers can be broken, or held back.
@MainActor private final class FakeServer: Server {
    enum Trouble { case lostBefore, lostAfter }
    var waiting = [pack(1), pack(2), pack(3)], halfOpen: [HalfOpenPack] = [], finished: [Int] = [], balance = 600
    /// What goes wrong with the next requests to open a pack.
    var trouble: [Trouble] = []
    var failsSaves = false
    let answers = Gate(), saves = Gate()

    func home() async throws -> HomeInfo {
        let answer = HomeInfo(waiting: waiting, halfOpen: halfOpen, tickets: 5, coins: balance, store: .init(nextPurchase: 1, coinPrice: 60, lanes: []))
        await answers.pass()
        return answer
    }

    func open(pack id: Int) async throws -> OpenedPack {
        let trouble = trouble.isEmpty ? nil : trouble.removeFirst()
        if trouble == .lostBefore { throw Broken() }
        if let i = waiting.firstIndex(where: { $0.id == id }) {
            let opened = waiting.remove(at: i)
            halfOpen.append(.init(id: id, set: opened.set, wrapper: opened.wrapper, cards: 11, seen: 0))
        }
        if trouble == .lostAfter { throw Broken() }
        return try await opening(of: id)
    }

    func opening(of id: Int) async throws -> OpenedPack {
        var opened = makePack()
        opened.id = id
        if finished.contains(id) {
            opened.seen = 11
            opened.finished = true
        } else {
            guard let found = halfOpen.first(where: { $0.id == id }) else { throw Broken() }
            opened.seen = found.seen
        }
        return opened
    }

    func save(seen: Int, of id: Int) async throws {
        if failsSaves { throw Broken() }
        await saves.pass()
        for i in halfOpen.indices where halfOpen[i].id == id { halfOpen[i].seen = seen }
    }

    func finish(pack id: Int) async throws {
        if failsSaves { throw Broken() }
        await saves.pass()
        if halfOpen.contains(where: { $0.id == id }) { balance += 20 }
        halfOpen.removeAll { $0.id == id }
    }
}

/// As web/src/session.test.ts, without what the store does.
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
        server.waiting = [pack(2), pack(3)]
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
}
