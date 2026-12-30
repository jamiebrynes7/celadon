import type { HomeInfo, WaitingPack } from '../api.ts';
import type { Notes } from '../notes.ts';
import type { Shelf } from '../session.ts';

const KEY = 'arrived';

/**
 * Which sets the player has seen arrive in the store. A set still has to arrive for as long as its gift waits and
 * this browser hasn't shown it. So it isn't missed after a lost answer or a closed page, and it isn't shown twice.
 */
export class Arrivals {
  private notes: Notes;
  private seen: string[];
  /** The sets that the player was in the store for, even if they left before there was anything to see. */
  private answered: string[] = [];

  constructor(notes: Notes) {
    this.notes = notes;
    try {
      this.seen = (notes.getItem(KEY) ?? '').split(' ');
    } catch {
      this.seen = [];
    }
  }

  /** The first packs of the sets that still have to arrive. */
  of(home?: HomeInfo): WaitingPack[] {
    return (home?.waiting ?? []).filter(({ isGift, set }) => isGift && !this.seen.includes(set.id));
  }

  /** Whether a set calls the player away from their packs. It does so once, so that they can leave before it has arrived. */
  isCalling(home: HomeInfo) {
    const [next] = this.of(home);
    return !!next && !this.answered.includes(next.set.id);
  }

  /** The player is in the store. */
  answer(home: HomeInfo) {
    const [next] = this.of(home);
    if (next) this.answered.push(next.set.id);
  }

  saw(set: string) {
    this.seen.push(set);
    try {
      this.notes.setItem(KEY, this.seen.join(' ').trim());
    } catch (error) {
      // Then it arrives again after a reload.
      console.warn('saving what arrived failed', error);
    }
  }

  /** Home as it was before those sets were unlocked. */
  before(home: HomeInfo): HomeInfo {
    const gifts = this.of(home);
    if (!gifts.length) return home;
    const isNew = ({ set }: { set: { id: string } }) => gifts.some((gift) => gift.set.id === set.id);
    return {
      ...home,
      waiting: home.waiting.filter((p) => !isNew(p)),
      store: { ...home.store, lanes: home.store.lanes.filter((l) => !isNew(l)) },
    };
  }

  /** The collection as it was before those sets were unlocked, so that a binder doesn't open ahead of its set's arrival. */
  shelfBefore(shelf: Shelf, home: HomeInfo): Shelf {
    const gifts = this.of(home);
    if (!gifts.length) return shelf;
    const isNew = (id: string) => gifts.some(({ set }) => set.id === id);
    return {
      ...shelf,
      sets: shelf.sets.map((set) => (isNew(set.id) ? { ...set, canOpen: false } : set)),
      binders: new Map([...shelf.binders].filter(([id]) => !isNew(id))),
    };
  }
}

/** What the banner says when a set arrives. */
export const welcome = (set: string) => [`${set} set unlocked!`, 'Have a gift pack on the house!'] as const;
