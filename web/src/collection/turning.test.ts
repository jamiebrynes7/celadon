import assert from 'node:assert/strict';
import { test } from 'node:test';
import { Turning, edgeOf } from './turning.ts';

function run(turning: Turning, seconds: number) {
  for (let t = 0; t < seconds; t += 1 / 60) {
    turning.step(1 / 60);
    for (const { root, tip } of turning.leaves) assert.ok(Math.min(root, tip.x) >= 0 && Math.max(root, tip.x) <= Math.PI, 'a leaf goes through the others');
  }
}

/** Drags over some frames, to this far, and lets go. */
function swipe(turning: Turning, to: number, frames: number, cancelled = false) {
  const grip = turning.grab(-1);
  for (let i = 1; i <= frames; i++) {
    grip.drag((to * i) / frames);
    turning.step(1 / 60);
  }
  return grip.release(cancelled);
}

test('a short flick turns a leaf, and a slow nudge lets it fall back', () => {
  const turning = new Turning(12, 11, 0);
  assert.ok(swipe(turning, -0.4, 7));
  assert.equal(turning.turned, 1);
  run(turning, 2);
  assert.equal(turning.leaves[0].tip.x.toFixed(2), '3.14');
  assert.ok(!swipe(turning, -0.24, 60));
  assert.equal(turning.turned, 1);
  assert.ok(swipe(turning, 0.4, 7));
  run(turning, 2);
  assert.deepEqual([turning.turned, turning.leaves[0].isMoving], [0, false]);
});

test('a drag that comes back, or that the system ends, turns nothing', () => {
  const turning = new Turning(12, 11, 3), grip = turning.grab(-1);
  for (const across of [-0.6, -1.2, -0.6, -0.1, -0.1, -0.1]) {
    grip.drag(across);
    run(turning, 0.1);
  }
  assert.ok(!grip.release(false));
  assert.ok(!swipe(turning, -1.2, 10, true));
  assert.equal(turning.turned, 3);
});

test('the last leaf only lifts, and before the first there is nothing to turn', () => {
  const turning = new Turning(12, 11, 11);
  assert.ok(!swipe(turning, -1.8, 10));
  run(turning, 2);
  assert.deepEqual([turning.turned, turning.leaves[11].isMoving], [11, false]);
  turning.goTo(0);
  run(turning, 3);
  assert.ok(!swipe(turning, 1.8, 10));
  assert.equal(turning.goTo(-1), false);
});

test('leaves in a row turn together, and what is below them is in view', () => {
  const turning = new Turning(6, 6, 1);
  assert.deepEqual(turning.inView, [0, 1]);
  turning.goTo(2);
  run(turning, 0.1);
  turning.goTo(3);
  run(turning, 0.1);
  assert.ok(turning.leaves[1].isMoving && turning.leaves[2].isMoving);
  assert.deepEqual(turning.inView, [0, 3]);
  run(turning, 3);
  assert.deepEqual(turning.inView, [2, 3]);
});

test('turned leaves open with the cover', () => {
  const turning = new Turning(6, 6, 2);
  turning.carry(1);
  assert.deepEqual(turning.leaves.map((leaf) => leaf.tip.x), [1, 1, 0, 0, 0, 0]);
  turning.carry(Math.PI);
  assert.deepEqual(turning.leaves.map((leaf) => leaf.tip.x), [Math.PI, Math.PI, 0, 0, 0, 0]);
  // Once it's open, turning a leaf takes it off the cover.
  turning.goTo(1);
  run(turning, 0.1);
  turning.carry(Math.PI);
  assert.ok(turning.leaves[1].tip.x < Math.PI);
});

test('a leaf that is held bends, and its edge stays with the finger', () => {
  for (const direction of [-1, 1]) {
    const turning = new Turning(12, 11, 5), grip = turning.grab(-1), leaf = turning.leaves[direction < 0 ? 5 : 4];
    for (const across of [0.4, 0.9, 1.5]) {
      grip.drag(direction * across);
      run(turning, 1);
      assert.ok(Math.abs(edgeOf(leaf.tip.x, -direction) - -direction * (1 - across)) < 0.02);
      assert.ok(turning.inView[0] <= 4 && turning.inView[1] >= (direction < 0 ? 6 : 5), 'nothing is below it');
      assert.ok((leaf.tip.x - leaf.root) * -direction > 0.4, 'it is stiff');
    }
  }
});

test('a binder that closes takes the page out of the hand', () => {
  for (const cancelled of [false, true]) {
    const turning = new Turning(6, 6, 2), grip = turning.grab(0);
    grip.drag(-1.5);
    run(turning, 0.3);
    turning.settle();
    grip.drag(-1.6);
    turning.carry(0.5);
    assert.equal(grip.release(cancelled), false);
    turning.carry(0.4);
    run(turning, 0.1);
    assert.deepEqual(turning.leaves.map((leaf) => leaf.tip.x), [0.4, 0.4, 0, 0, 0, 0]);
    assert.equal(turning.turned, 2);
  }
});
