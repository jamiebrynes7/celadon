import assert from 'node:assert/strict';
import { test } from 'node:test';
import { movedAfter } from './tally.ts';

test('coins move one by one after a pause, and all of them arrive within three seconds', () => {
  for (const coins of [1, 5, 28, 300]) {
    assert.equal(movedAfter(0, coins), 0);
    assert.equal(movedAfter(700, coins), 0);
    assert.equal(movedAfter(3000, coins), coins);
    let before = 0;
    for (let ms = 0; ms < 3000; ms += 16) {
      const moved = movedAfter(ms, coins);
      assert.ok(Number.isInteger(moved) && moved >= before && moved <= coins);
      if (coins < 30) assert.ok(moved - before <= 1, `${coins} coins skip a number`);
      before = moved;
    }
  }
});
