import type { HomeInfo, SetInfo } from '../api.ts';

/** The sets that the server doesn't have yet, by the ID that it will give them. They are in the order they came out, but the reprint is last. */
const SETS: SetInfo[] = [
  { id: 'base5', name: 'Team Rocket' }, { id: 'gym1', name: 'Gym Heroes' },
  { id: 'gym2', name: 'Gym Challenge' }, { id: 'neo1', name: 'Neo Genesis' }, { id: 'neo2', name: 'Neo Discovery' },
  { id: 'neo3', name: 'Neo Revelation' }, { id: 'neo4', name: 'Neo Destiny' }, { id: 'base4', name: 'Base Set 2' },
];

/** What opens a set that is still to come: the cards of the set before it. */
export type Condition = {
  before: string;
  /** Only for the next one: how many of those cards the player has. */
  progress?: { seen: number; needed: number };
};

export type ComingSet = { set: SetInfo; condition: Condition };

/** The sets that come after the ones the server has. */
export const setsAfter = (known: SetInfo[]) => SETS.filter(({ id }) => !known.some((set) => set.id === id));

/** The sets that the store doesn't sell yet, because they are locked or the server doesn't have them. */
export function comingAfter({ store: { lanes }, sets }: Pick<HomeInfo, 'store' | 'sets'>): ComingSet[] {
  const known = sets.map(({ set }) => set);
  const coming = [...known, ...setsAfter(known)].filter(({ id }) => !lanes.some(({ set }) => set.id === id)), last = lanes.at(-1)?.set;
  const progress = sets.find(({ set }) => set.id === last?.id);
  return coming.map((set, i) => ({ set, condition: { before: (i ? coming[i - 1] : last)?.name ?? '', progress: i ? undefined : progress } }));
}

/** The same in words, for whoever can't see the hanger. */
export const inWords = ({ before, progress }: Condition) => (
  progress ? `${progress.seen} of ${progress.needed} commons and uncommons of ${before}` : `Comes after ${before}`
);
