/// Which sets the player has seen arrive in the store (web/src/store/arrivals.ts). A set still has to arrive for as long as its
/// gift waits and this phone hasn't shown it. So it isn't missed after a lost answer or a closed app, and it isn't shown twice.
public struct Arrivals {
    package private(set) var seen: Set<String>
    /// The sets that the player was in the store for, even if they left before there was anything to see.
    private var answered: Set<String> = []
    private let keep: (Set<String>) throws -> Void

    /// seen is what was kept. If keeping fails, a set arrives again after a restart.
    public init(seen: Set<String>, keep: @escaping (Set<String>) throws -> Void) {
        self.seen = seen
        self.keep = keep
    }

    /// The first packs of the sets that still have to arrive.
    func of(_ home: HomeInfo?) -> [WaitingPack] { (home?.waiting ?? []).filter { $0.isGift && !seen.contains($0.set.id) } }

    /// Whether a set calls the player away from their packs. It does so once, so that they can leave before it has arrived.
    func isCalling(_ home: HomeInfo) -> Bool { of(home).first.map { !answered.contains($0.set.id) } ?? false }

    /// The player is in the store.
    mutating func answer(_ home: HomeInfo) {
        if let next = of(home).first { answered.insert(next.set.id) }
    }

    package mutating func saw(_ set: String) {
        seen.insert(set)
        try? keep(seen)
    }

    /// Home as it was before those sets were unlocked.
    func before(_ home: HomeInfo) -> HomeInfo {
        let new = Set(of(home).map(\.set.id))
        var before = home
        before.waiting.removeAll { new.contains($0.set.id) }
        before.store.lanes.removeAll { new.contains($0.set.id) }
        return before
    }
}
