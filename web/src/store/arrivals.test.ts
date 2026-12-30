import assert from 'node:assert/strict';
import { test } from 'node:test';
import type { HomeInfo, WaitingPack } from '../api.ts';
import { Arrivals } from './arrivals.ts';

const BASE = { id: 'base1', name: 'Base Set' }, JUNGLE = { id: 'base2', name: 'Jungle' };
const wrapper = { id: 'a', name: 'A', tint: '#000' };
const pack = (id: number, set = BASE, isGift = false): WaitingPack => ({ id, set, wrapper, isGift });

/** Jungle is unlocked, and these packs wait. */
const home = (...waiting: WaitingPack[]): HomeInfo => ({
  now: 0, nextTicketAt: 1, waiting, halfOpen: [], tickets: 1, coins: 0,
  store: { nextPurchase: 1, coinPrice: 60, lanes: [BASE, JUNGLE].map((set) => ({ set, wrapper, lastPurchase: 0 })) },
  sets: [BASE, JUNGLE].map((set) => ({ set, seen: 0, needed: 32 })),
});

function notes() {
  const kept = new Map<string, string>();
  return { getItem: (key: string) => kept.get(key) ?? null, setItem: (key: string, value: string) => void kept.set(key, value) };
}

test('a set arrives for as long as its gift waits and it was not seen, also after a reload', () => {
  const kept = notes(), gift = pack(2, JUNGLE, true), now = home(pack(1), gift);
  assert.deepEqual(new Arrivals(kept).of(now), [gift]);
  const reloaded = new Arrivals(kept);
  assert.deepEqual(reloaded.of(now), [gift]);
  reloaded.saw('base2');
  assert.deepEqual(reloaded.of(now), []);
  assert.deepEqual(new Arrivals(kept).of(now), []);
});

test('nothing arrives without a gift, or once that was opened', () => {
  const arrivals = new Arrivals(notes());
  assert.deepEqual(arrivals.of(undefined), []);
  assert.deepEqual(arrivals.of(home(pack(1), pack(3, JUNGLE))), []);
});

test('until a set was seen, home is as it was before', () => {
  const arrivals = new Arrivals(notes()), now = home(pack(1), pack(2, JUNGLE, true));
  const before = arrivals.before(now);
  assert.deepEqual(before.waiting.map(({ id }) => id), [1]);
  assert.deepEqual(before.store.lanes.map(({ set }) => set.id), ['base1']);
  arrivals.saw('base2');
  assert.deepEqual(arrivals.before(now), now);
});

test('a set arrives once per page if the browser keeps nothing', () => {
  const refuse = () => { throw new Error('refused'); }, { warn } = console;
  console.warn = () => {};
  const arrivals = new Arrivals({ getItem: refuse, setItem: refuse }), now = home(pack(2, JUNGLE, true));
  assert.equal(arrivals.of(now).length, 1);
  arrivals.saw('base2');
  assert.equal(arrivals.of(now).length, 0);
  console.warn = warn;
});

test('a set calls the player to the store once, and still arrives if they left too early', () => {
  const arrivals = new Arrivals(notes()), now = home(pack(2, JUNGLE, true));
  assert.ok(arrivals.isCalling(now));
  arrivals.answer(now);
  assert.ok(!arrivals.isCalling(now));
  assert.equal(arrivals.of(now).length, 1);
  assert.ok(!arrivals.isCalling(home(pack(1))));
});

test('the binder of a set stays shut until the set has arrived', () => {
  const arrivals = new Arrivals(notes()), now = home(pack(2, JUNGLE, true)), sets = [BASE, JUNGLE];
  const shelf = {
    sets: sets.map((set) => ({ ...set, cards: 1, owned: 0, canOpen: true, colour: '#000000' })), symbols: {},
    binders: new Map(sets.map((set) => [set.id, { set, foil: 'starlight', pockets: [] }])),
  };
  const open = () => {
    const { sets, binders } = arrivals.shelfBefore(shelf, now);
    return [sets.filter(({ canOpen }) => canOpen).map(({ id }) => id), [...binders.keys()]];
  };
  assert.deepEqual(open(), [['base1'], ['base1']]);
  arrivals.saw('base2');
  assert.deepEqual(open(), [['base1', 'base2'], ['base1', 'base2']]);
});
