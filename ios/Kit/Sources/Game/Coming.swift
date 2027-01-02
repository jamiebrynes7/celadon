import Drawing

/// A set that the store doesn't sell yet, because it is locked or the server doesn't have it (web/src/store/coming.ts).
package struct ComingSet: Equatable {
    /// What opens it: the cards of the set before it.
    package struct Condition: Equatable {
        var before: String
        /// Only for the next one: how many of those cards the player has.
        var progress: CardsSeen?

        package init(before: String, progress: CardsSeen? = nil) {
            self.before = before
            self.progress = progress
        }

        /// For VoiceOver.
        var words: String {
            progress.map { "\($0.seen) of \($0.needed) commons and uncommons of \(before)" } ?? "Comes after \(before)"
        }
    }

    var set: SetInfo, condition: Condition

    /// The sets that the server doesn't have yet, by the ID that it will give them. They are in the order they came out, but the
    /// reprint is last.
    private static let later: [SetInfo] = [
        .init(id: "base5", name: "Team Rocket"), .init(id: "gym1", name: "Gym Heroes"), .init(id: "gym2", name: "Gym Challenge"), .init(id: "neo1", name: "Neo Genesis"),
        .init(id: "neo2", name: "Neo Discovery"), .init(id: "neo3", name: "Neo Revelation"), .init(id: "neo4", name: "Neo Destiny"), .init(id: "base4", name: "Base Set 2"),
    ]

    /// The sets that come after the ones that the server has.
    static func after(_ known: [SetInfo]) -> [SetInfo] { later.filter { set in !known.contains { $0.id == set.id } } }

    static func after(_ home: HomeInfo) -> [ComingSet] {
        let known = home.sets.map(\.set), lanes = home.store.lanes.map(\.set), last = lanes.last
        // r[impl store.coming]
        let sets = (known + after(known)).filter { set in !lanes.contains { $0.id == set.id } }
        // r[impl store.coming.progress]
        let progress = home.sets.first { $0.set.id == last?.id }.map { CardsSeen(seen: $0.seen, needed: $0.needed) }
        return sets.enumerated().map { i, set in
            ComingSet(set: set, condition: .init(before: (i > 0 ? sets[i - 1] : last)?.name ?? "", progress: i > 0 ? nil : progress))
        }
    }
}
