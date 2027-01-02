import Observation

/// What the game asks of the server.
public protocol Server: Sendable {
    func home() async throws -> HomeInfo
    func collection() async throws -> CollectionInfo
    /// What is in the binder of an unlocked set.
    func binder(of set: String) async throws -> BinderInfo
    /// Opens a waiting pack. One that is open already is returned as it is.
    func open(pack: Int) async throws -> OpenedPack
    func opening(of pack: Int) async throws -> OpenedPack
    func save(seen: Int, of pack: Int) async throws
    /// The summary was reached, which pays for the duplicates.
    func finish(pack: Int) async throws
    /// Takes the front pack of a set and pays for it. Asking again for a number that was used returns the pack it took, and pays
    /// nothing. Throws a TakenError if that was one of another set.
    func take(purchase: Int, set: String, payment: Payment) async throws -> WaitingPack
    /// Why there was no answer, for the player.
    func words(for error: any Error) -> String
}

/// The pack was finished on another device, and this one didn't know.
public struct FinishedError: Error {}

/// What the player has and does, as far as this device knows, and how that reaches the server (web/src/session.ts).
@MainActor @Observable
public final class Session {
    /// What to open: a waiting pack, or a half-open one to carry on with.
    public enum Choice: Equatable, Sendable {
        case waiting(Int), halfOpen(Int)

        public var pack: Int {
            switch self { case let .waiting(id), let .halfOpen(id): id }
        }
    }

    private enum Failure { case finishedElsewhere, didNotOpen(Choice), taken(Payment), notBought(FrontPack, Payment) }

    /// Kept up to date by the player's own doings, so it is right even while the server can't be reached. Only which pack comes
    /// to the front of a lane waits for the server.
    public private(set) var home: HomeInfo?
    /// The collection as the server last told it.
    public private(set) var shelf: Shelf?
    private var failure: Failure?
    @ObservationIgnored private let server: any Server
    @ObservationIgnored private var isOpening = false
    @ObservationIgnored private var isBuying = false
    @ObservationIgnored private var saves: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored private var lastSave = 0
    /// Changes whenever an answer about home that is still on its way would be out of date.
    @ObservationIgnored private var version = 0
    /// The same for an answer about the collection.
    @ObservationIgnored private var shelfVersion = 0

    public init(server: any Server, home: HomeInfo? = nil) {
        self.server = server
        self.home = home
    }

    /// Whether something the player did is still on its way to the server.
    public var isSaving: Bool { isOpening || isBuying || !saves.isEmpty }

    /// Waits until all that was turned over so far has reached the server, or failed to.
    public func settle() async {
        for save in saves.values { await save.value }
    }

    /// Asks the server for home. Returns false if the answer came too late to be right.
    @discardableResult
    public func refresh() async throws -> Bool {
        version += 1
        let asked = version
        // Otherwise home could still show an opening as it was before the last save.
        await settle()
        let answer = try await server.home()
        guard asked == version, !isOpening else { return false }
        home = answer
        return true
    }

    /// Asks the server for the collection. Returns false if a later call has overtaken it.
    @discardableResult
    public func refreshShelf() async throws -> Bool {
        shelfVersion += 1
        let asked = shelfVersion, server = server
        // Cards that were just turned over belong in it.
        await settle()
        var shelf = Shelf(collection: try await server.collection())
        try await withThrowingTaskGroup(of: (String, BinderInfo).self) { group in
            for set in shelf.collection.sets where set.canOpen { group.addTask { (set.id, try await server.binder(of: set.id)) } }
            for try await (set, binder) in group { shelf.binders[set] = binder }
        }
        guard asked == shelfVersion else { return false }
        self.shelf = shelf
        return true
    }

    /// Opens a waiting pack or returns to a half-open one. Trying again after a failure asks for the same pack.
    public func open(_ choice: Choice) async throws -> OpenedPack {
        isOpening = true
        failure = nil
        defer { isOpening = false }
        do {
            var opened = switch choice {
            case let .waiting(id): try await server.open(pack: id)
            case let .halfOpen(id): try await server.opening(of: id)
            }
            // The last card's save may have failed, or still be on its way.
            if let known = home?.halfOpen.first(where: { $0.id == opened.id })?.seen, known > opened.seen {
                opened.seen = known
                saveSeen(opened)
            }
            remember(opened)
            if opened.finished { throw FinishedError() }
            return opened
        } catch {
            failure = error is FinishedError ? .finishedElsewhere : .didNotOpen(choice)
            throw error
        }
    }

    /// Whether the player has what a pack costs. During a purchase the answer is no longer about what they see.
    public func canPay(_ payment: Payment) -> Bool { !isBuying && home?.canAfford(payment) == true }

    /// Takes a pack in front. Returns whether the server confirmed it, and home has it then. The purchase is the one that the
    /// player was shown, even if home knows of newer ones, so that they get the pack they saw or none. After a failure, trying
    /// again asks for the same purchase. Without canPay it does nothing.
    public func take(_ pack: FrontPack, with payment: Payment) async -> Bool {
        guard let price = home?.store.coinPrice, canPay(payment) else { return false }
        isBuying = true
        failure = nil
        defer { isBuying = false }
        // r[impl store.app.unsaved-coins]
        // Coins of a pack that was just finished are only there once that is saved.
        await settle()
        do { remember(try await server.take(purchase: pack.purchase, set: pack.set.id, payment: payment), as: pack.purchase, for: payment, price) } catch {
            // r[impl store.app.taken-elsewhere]
            failure = error is TakenError ? .taken(payment) : .notBought(pack, payment)
            return false
        }
        return true
    }

    private func remember(_ bought: WaitingPack, as purchase: Int, for payment: Payment, _ price: Int) {
        version += 1
        // r[impl store.app.same-pack]
        // Home may have it already, if an answer was lost before.
        guard var home, home.store.nextPurchase <= purchase else { return }
        switch payment {
        case .ticket: home.tickets -= 1
        case .coins: home.coins -= price
        }
        home.waiting.append(bought)
        home.store.nextPurchase = purchase + 1
        for i in home.store.lanes.indices where home.store.lanes[i].set.id == bought.set.id { home.store.lanes[i] = Lane(set: bought.set, lastPurchase: purchase) }
        self.home = home
    }

    public func clearTrouble() { failure = nil }

    /// What to tell the player about what they tried last, until they try something else. It may turn out to have worked.
    public var trouble: String? {
        switch failure {
        case nil: return nil
        case .finishedElsewhere: return "You finished that pack on another device"
        case let .didNotOpen(choice):
            if case let .waiting(id) = choice, let home, !home.waiting.contains(where: { $0.id == id }) { return nil }
            return "The pack didn’t open. Try it again"
        case let .taken(payment): return "The store changed on another device" + (canAfford(payment) ? ". Try it again" : "")
        case let .notBought(pack, payment):
            // r[impl store.app.lost-answer]
            if home?.store.lanes.contains(where: { $0.set.id == pack.set.id && $0.lastPurchase >= pack.purchase }) == true { return "It worked after all. The pack is under Packs" }
            return canAfford(payment) ? "That didn’t work. Try it again" : nil
        }
    }

    private func canAfford(_ payment: Payment) -> Bool { home?.canAfford(payment) ?? true }

    /// The first count cards are turned over. If saving fails, the next card's save covers it.
    public func see(_ opened: inout OpenedPack, _ count: Int) {
        opened.seen = max(opened.seen, count)
        remember(opened)
        saveSeen(opened)
    }

    /// The summary is reached. If saving fails, the pack is half-open again once the server says so.
    public func finish(_ opened: inout OpenedPack) {
        opened.finished = true
        remember(opened)
        let id = opened.id
        save { try await $0.finish(pack: id) }
    }

    private func saveSeen(_ opened: OpenedPack) {
        let id = opened.id, seen = opened.seen
        save { try await $0.save(seen: seen, of: id) }
    }

    private func remember(_ opened: OpenedPack) {
        version += 1
        guard var home else { return }
        let id = opened.id, listed = home.halfOpen.firstIndex { $0.id == id }
        // The server pays for the duplicates as the pack is finished, so while home still had it, the balance was without them.
        if opened.finished, listed != nil || home.waiting.contains(where: { $0.id == id }) { home.coins += opened.coins }
        let now = HalfOpenPack(id: id, set: opened.set, wrapper: opened.wrapper, cardBack: opened.cardBack, cards: opened.cards.count, seen: opened.seen)
        switch (listed, opened.finished) {
        case let (i?, true): home.halfOpen.remove(at: i)
        case let (i?, false): home.halfOpen[i] = now
        case (nil, false): home.halfOpen.append(now)
        case (nil, true): break
        }
        home.waiting.removeAll { $0.id == id }
        self.home = home
    }

    /// Nothing on screen waits for a save.
    private func save(_ work: @escaping @Sendable (any Server) async throws -> Void) {
        lastSave += 1
        let key = lastSave, server = server
        saves[key] = Task {
            // What failed isn't said: the player can go on, and the next save covers it.
            try? await work(server)
            saves[key] = nil
        }
    }
}
