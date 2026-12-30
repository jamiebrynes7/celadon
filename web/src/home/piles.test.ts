import assert from 'node:assert/strict';
import { test } from 'node:test';
import { pilesOf } from './piles.ts';

const wrapper = (id: string) => ({ id, name: id, tint: '#000' });
const pack = (id: number, set: string, look: string) => ({ id, set: { id: set, name: set }, wrapper: wrapper(look), isGift: false });
const lane = (set: string) => ({ set: { id: set, name: set }, wrapper: wrapper('a'), lastPurchase: 0 });

test('packs lie in a pile per set in the order of the store, whatever their wrapper, with the newest on top', () => {
  const piles = pilesOf([pack(9, 'one', 'a'), pack(3, 'two', 'a'), pack(4, 'one', 'b'), pack(5, 'one', 'a')], [lane('one'), lane('two')]);
  assert.deepEqual(piles.map(({ set, packs }) => [set.id, packs.map(({ id }) => id)]), [['one', [4, 5, 9]], ['two', [3]]]);
});

test('a set that the store no longer has comes last', () => {
  assert.deepEqual(pilesOf([pack(1, 'gone', 'a'), pack(2, 'one', 'a')], [lane('one')]).map(({ set }) => set.id), ['one', 'gone']);
});
