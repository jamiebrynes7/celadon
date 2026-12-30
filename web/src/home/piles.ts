import type { Lane, WaitingPack } from '../api.ts';

/** The waiting packs of a set. The oldest comes first, and the last one lies on top. */
export type SetPile = { set: WaitingPack['set']; packs: WaitingPack[] };

/** A pile for each set, in the order of the store. */
export function pilesOf(waiting: WaitingPack[], lanes: Lane[]): SetPile[] {
  const piles = new Map<string, SetPile>();
  for (const pack of [...waiting].sort((a, b) => a.id - b.id)) {
    const pile = piles.get(pack.set.id) ?? { set: pack.set, packs: [] };
    pile.packs.push(pack);
    piles.set(pack.set.id, pile);
  }
  const lane = ({ set }: SetPile) => {
    const i = lanes.findIndex((l) => l.set.id === set.id);
    return i < 0 ? lanes.length : i;
  };
  return [...piles.values()].sort((a, b) => lane(a) - lane(b));
}
