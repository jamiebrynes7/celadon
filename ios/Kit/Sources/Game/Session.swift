import Observation

/// What the game asks of the server.
public protocol Server: Sendable {
    func home() async throws -> HomeInfo
    /// Opens a waiting pack. One that is open already is returned as it is.
    func open(pack: Int) async throws -> OpenedPack
    func opening(of pack: Int) async throws -> OpenedPack
    func save(seen: Int, of pack: Int) async throws
    /// The summary was reached, which pays for the duplicates.
    func finish(pack: Int) async throws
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

    private enum Failure { case finishedElsewhere, didNotOpen(Choice) }

    /// Kept up to date by the player's own doings, so it is right even while the server can't be reached.
    public private(set) var home: HomeInfo?
    private var failure: Failure?
    @ObservationIgnored private let server: any Server
    @ObservationIgnored private var isOpening = false
    @ObservationIgnored private var saves: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored private var lastSave = 0
    /// Changes whenever an answer about home that is still on its way would be out of date.
    @ObservationIgnored private var version = 0

    public init(server: any Server, home: HomeInfo? = nil) {
        self.server = server
        self.home = home
    }

    /// Whether something the player did is still on its way to the server.
    public var isSaving: Bool { isOpening || !saves.isEmpty }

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

    public func clearTrouble() { failure = nil }

    /// What to tell the player about what they tried last, until they try something else. It may turn out to have worked.
    public var trouble: String? {
        switch failure {
        case nil: return nil
        case .finishedElsewhere: return "You finished that pack on another device"
        case let .didNotOpen(choice):
            if case let .waiting(id) = choice, let home, !home.waiting.contains(where: { $0.id == id }) { return nil }
            return "The pack didn’t open. Try it again"
        }
    }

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
