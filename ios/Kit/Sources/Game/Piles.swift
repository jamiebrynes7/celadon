import Drawing

/// The waiting packs of a set (web/src/home/piles.ts). The oldest comes first, and the last one lies on top.
struct SetPile {
    var set: SetInfo, packs: [WaitingPack]

    /// A pile for each set, in the order of the store. A set that the store doesn't have comes last.
    static func of(_ waiting: [WaitingPack], lanes: [Lane]) -> [SetPile] {
        var piles: [SetPile] = []
        for pack in waiting.sorted(by: { $0.id < $1.id }) {
            if let i = piles.firstIndex(where: { $0.set.id == pack.set.id }) { piles[i].packs.append(pack) } else { piles.append(.init(set: pack.set, packs: [pack])) }
        }
        func lane(_ pile: SetPile) -> Int { lanes.firstIndex { $0.set.id == pile.set.id } ?? lanes.count }
        return piles.enumerated().sorted { (lane($0.element), $0.offset) < (lane($1.element), $1.offset) }.map(\.element)
    }
}

/// What is printed on a wrapper, with stand-ins for the pictures that are missing.
package struct PackArt: Equatable {
    package var front: Art, back: Art

    package init(front: Art, back: Art) {
        self.front = front
        self.back = back
    }

    init(_ set: SetInfo, _ wrapper: WrapperInfo, without missing: Set<Art>) {
        func plain(isBack: Bool) -> Art { .plainWrapper(set: set.name, name: wrapper.name, colour: Colours.parse(wrapper.tint), isBack: isBack) }
        front = .of(wrapper.front, without: missing, or: plain(isBack: false))
        back = .of(wrapper.back, without: missing, or: plain(isBack: true))
    }
}

extension Art {
    static func of(_ path: String?, without missing: Set<Art>, or standIn: Art) -> Art {
        guard let image = path.map(Art.image), !missing.contains(image) else { return standIn }
        return image
    }
}

// What to load before it is shown. For what can't be had there are stand-ins.

public extension HomeInfo {
    /// The pictures of everything that lies on the table and hangs in the store, and the store's signs.
    var art: Set<Art> {
        let wrappers = waiting.map(\.wrapper) + halfOpen.map(\.wrapper) + store.lanes.compactMap(\.wrapper)
        return Set((wrappers.flatMap { [$0.front, $0.back] } + halfOpen.map(\.cardBack)).compactMap { $0.map(Art.image) }).union(StorePhase.signs(for: self))
    }
}

public extension OpenedPack {
    var wrapperArt: Set<Art> { Set([wrapper.front, wrapper.back, cardBack].compactMap { $0.map(Art.image) }) }
    /// The pictures of its cards. They don't hold anything up until the cards are out of the wrapper.
    var cardArt: Set<Art> { Set(cards.flatMap { [$0.image.map(Art.image), $0.mask.map(Art.mask)].compactMap(\.self) }) }
}
