import Foundation
@testable import Game

private let set = SetInfo(id: "base1", name: "Base Set"), jungle = SetInfo(id: "base2", name: "Jungle")
func design(_ id: String) -> WrapperInfo { WrapperInfo(id: id, name: id, tint: "#000000") }
private func pack(_ id: Int, _ wrapper: String = "charizard") -> WaitingPack { WaitingPack(id: id, set: set, wrapper: design(wrapper)) }

struct Broken: Error {}

/// A gate that is open until it is held.
@MainActor final class Gate {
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
@MainActor final class FakeServer: Server {
    enum Trouble { case lostBefore, lostAfter }
    var waiting = [pack(1), pack(2), pack(3)], halfOpen: [HalfOpenPack] = [], finished: [Int] = [], tickets = 5, balance = 600, price = 60
    /// The packs that were taken, in the order of their purchases, and the numbers that were asked for.
    var taken: [WaitingPack] = [], purchases: [Int] = []
    var front = "venusaur"
    var sync: Sync?
    /// The set after the first one is unlocked, of which finishing a pack is enough.
    var hasJungle = false, unlocksJungle = false
    /// What goes wrong with the next requests to open or take a pack.
    var trouble: [Trouble] = []
    var failsSaves = false, failsHome = false
    let answers = Gate(), saves = Gate(), sales = Gate()

    var lanes: [Lane] {
        func last(_ set: SetInfo) -> Int { (taken.lastIndex { $0.set.id == set.id } ?? -1) + 1 }
        return [Lane(set: set, wrapper: design(front), lastPurchase: last(set))] + (hasJungle ? [Lane(set: jungle, wrapper: design("scyther"), lastPurchase: last(jungle))] : [])
    }

    func home() async throws -> HomeInfo {
        if failsHome { throw Broken() }
        let answer = HomeInfo(
            nextTicketAt: 3_600_000, waiting: waiting, halfOpen: halfOpen, tickets: tickets, coins: balance, store: .init(nextPurchase: taken.count + 1, coinPrice: price, lanes: lanes),
            sets: [.init(set: set, seen: hasJungle ? 64 : 17, needed: 64), .init(set: jungle, seen: 0, needed: 32)], sync: sync
        )
        await answers.pass()
        return answer
    }

    /// As another device would, or this one.
    func sell(_ payment: Payment = .ticket, of other: SetInfo? = nil) {
        let sold = WaitingPack(id: 101 + taken.count, set: other ?? set, wrapper: design(front))
        taken.append(sold)
        waiting.append(sold)
        switch payment {
        case .ticket: tickets -= 1
        case .coins: balance -= price
        }
        front = "blastoise"
    }

    func take(purchase: Int, set id: String, payment: Payment) async throws -> WaitingPack {
        purchases.append(purchase)
        let trouble = trouble.isEmpty ? nil : trouble.removeFirst()
        await sales.pass()
        if trouble == .lostBefore { throw Broken() }
        if purchase <= taken.count, taken[purchase - 1].set.id != id { throw TakenError() }
        if purchase == taken.count + 1 { sell(payment, of: id == jungle.id ? jungle : nil) }
        if trouble == .lostAfter { throw Broken() }
        return taken[purchase - 1]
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
        if unlocksJungle, !hasJungle { unlockJungle() }
    }

    func unlockJungle() {
        hasJungle = true
        waiting.append(WaitingPack(id: 50, set: jungle, wrapper: design("flareon"), isGift: true))
    }

    // MARK: The collection

    /// What the player has of each set, by the places of the cards, and what the server's answers are held back by.
    var owned: [String: Set<Int>] = ["base1": Set(0 ..< 20)], failsShelf = false
    let shelves = Gate()
    /// How often it was asked for the collection.
    private(set) var looks = 0
    /// Jungle's icon, if it is another than at first.
    var symbol: String?

    func collection() async throws -> CollectionInfo {
        looks += 1
        if failsShelf { throw Broken() }
        var answer = makeShelf(owned: owned, hasJungle: hasJungle).collection
        if let symbol { answer.symbols["base2"] = symbol }
        await shelves.pass()
        return answer
    }

    func binder(of set: String) async throws -> BinderInfo {
        guard !failsShelf, let binder = makeShelf(owned: owned, hasJungle: hasJungle).binders[set] else { throw Broken() }
        return binder
    }

    nonisolated func words(for _: any Error) -> String { "No answer" }
}
