import assert from 'node:assert/strict';
import { test } from 'node:test';
import { Press, type Outcome } from './gestures.ts';

/** Moves a finger by (dx, dy) in ms milliseconds, at an even speed, then holds it still for `hold`, which sends no moves. */
function swipe(dx: number, dy: number, ms: number, hold = 0): Outcome {
  const press = new Press({ x: 200, y: 400, t: 1000 });
  const steps = Math.max(1, Math.round(ms / 16));
  for (let i = 1; i <= steps; i++) press.move({ x: 200 + (dx * i) / steps, y: 400 + (dy * i) / steps, t: 1000 + (ms * i) / steps });
  return press.lift({ x: 200 + dx, y: 400 + dy, t: 1000 + ms + hold });
}

test('a short press that stays put is a tap', () => {
  assert.equal(swipe(0, 0, 80).kind, 'tap');
  assert.equal(swipe(6, 5, 200).kind, 'tap');
});

test('a long press is not a tap', () => {
  assert.equal(swipe(0, 0, 100, 400).kind, 'drag');
});

test('a finger that wanders and comes back is not a tap', () => {
  const press = new Press({ x: 0, y: 0, t: 0 });
  press.move({ x: 30, y: 0, t: 60 });
  press.move({ x: 0, y: 0, t: 120 });
  assert.equal(press.lift({ x: 0, y: 0, t: 130 }).kind, 'drag');
});

test('a finger that lifts far away without a move in between is not a tap', () => {
  const press = new Press({ x: 0, y: 0, t: 0 });
  assert.equal(press.lift({ x: 0, y: 90, t: 100 }).kind, 'drag');
});

test('a short fast swipe is a flick, in its direction', () => {
  const right = swipe(120, 10, 120), left = swipe(-120, 10, 120);
  assert.ok(right.kind === 'flick' && left.kind === 'flick');
  assert.equal(right.dir, 1);
  assert.equal(left.dir, -1);
  assert.equal(Math.round(right.vx), 1000);
  assert.equal(Math.round(left.vx), -1000);
});

test('a flick still counts when a slow frame leaves it a single move', () => {
  for (const up of [100, 108]) {
    const press = new Press({ x: 0, y: 0, t: 0 });
    press.move({ x: 200, y: 0, t: 100 });
    assert.equal(press.lift({ x: 200, y: 0, t: up }).kind, 'flick');
  }
});

test('a slow drag is not a flick, however far it goes', () => {
  assert.equal(swipe(120, 0, 400).kind, 'drag');
  assert.equal(swipe(300, 0, 900).kind, 'drag');
});

test('a fast swipe that stops before the finger lifts is not a flick', () => {
  assert.equal(swipe(120, 0, 60, 100).kind, 'drag');
  assert.equal(swipe(120, 0, 60, 180).kind, 'drag');
});

test('a swipe up or down is not a flick', () => {
  assert.equal(swipe(20, 150, 120).kind, 'drag');
  assert.equal(swipe(80, -80, 120).kind, 'drag');
});
