import assert from 'node:assert/strict';
import { test } from 'node:test';
import { Wheel } from './wheel.ts';

/** Sends one turn of the wheel per frame, and returns the pages that turned. */
function roll(wheel: Wheel, moves: number[]) {
  return moves.reduce((pages, dx) => {
    const by = dx ? wheel.push(dx) : 0;
    wheel.step(1 / 60);
    return pages + by;
  }, 0);
}

const swipe = [4, 14, 30, 42, 38, 30, 24, 19, 15, 12, 10, 8, 6, 5, 4, 3, 3, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1];

test('a swipe on a trackpad turns one page, however long it coasts', () => assert.equal(roll(new Wheel(), swipe), 1));
test('a second swipe while the first still coasts turns another', () => assert.equal(roll(new Wheel(), [...swipe, ...swipe]), 2));
test('each notch of a mouse wheel turns a page, in either direction', () => {
  const pause = Array(12).fill(0), wheel = new Wheel();
  assert.equal(roll(wheel, [100, ...pause, 100, ...pause, 100, ...pause]), 3);
  assert.equal(roll(wheel, [-100, ...pause]), -1);
});
test('a finger that rests on the trackpad turns nothing', () => assert.equal(roll(new Wheel(), [1, 0, 0, 2, 0, 0, -1, 0, 0, 1]), 0));
