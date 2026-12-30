import assert from 'node:assert/strict';
import { test } from 'node:test';
import { comingAfter, inWords } from './coming.ts';

const SETS = [['base1', 'Base Set', 17, 64], ['base2', 'Jungle', 3, 32], ['base3', 'Fossil', 0, 32]] as const;
const wrapper = { id: 'a', name: 'A', tint: '#000' };

/** The server has all of SETS, and this many are unlocked. */
const home = (unlocked: number) => ({
  store: { nextPurchase: 1, coinPrice: 60, lanes: SETS.slice(0, unlocked).map(([id, name]) => ({ set: { id, name }, wrapper, lastPurchase: 0 })) },
  sets: SETS.map(([id, name, seen, needed]) => ({ set: { id, name }, seen, needed })),
});

test('a set that the server has is still to come until it is unlocked', () => {
  assert.deepEqual(comingAfter(home(1)).slice(0, 3).map(({ set }) => set.name), ['Jungle', 'Fossil', 'Team Rocket']);
  assert.equal(comingAfter(home(2))[0].set.name, 'Fossil');
});

test('only the next set says how far it is, by the cards of the one before', () => {
  const [next, ...later] = comingAfter(home(1)).map(({ condition }) => condition);
  assert.deepEqual(next, { before: 'Base Set', progress: { set: { id: 'base1', name: 'Base Set' }, seen: 17, needed: 64 } });
  assert.equal(inWords(next), '17 of 64 commons and uncommons of Base Set');
  assert.ok(later.every(({ progress }) => !progress));
  assert.equal(inWords(later[0]), 'Comes after Jungle');
});

test('the next set says so too if the server does not have it yet', () => {
  const [next] = comingAfter(home(3));
  assert.equal(next.set.name, 'Team Rocket');
  assert.equal(inWords(next.condition), '0 of 32 commons and uncommons of Fossil');
});

test('a set of the server that this page does not know comes before the ones it does', () => {
  const { store, sets } = home(3), known = [...sets, { set: { id: 'new1', name: 'New' }, seen: 0, needed: 9 }];
  assert.deepEqual(comingAfter({ store, sets: known }).slice(0, 2).map(({ set }) => set.name), ['New', 'Team Rocket']);
});
