import assert from 'node:assert/strict';
import { test } from 'node:test';
import { Scroll } from './scroll.ts';

const FRAME = 1 / 60;

function wall(step: number) {
  const scroll = new Scroll();
  scroll.bound(0, 40, step);
  const wait = (seconds: number) => { for (let t = 0; t < seconds; t += FRAME) scroll.step(FRAME); };
  /** Drags by this much within a time, and lets go at the end. */
  const swipe = (dx: number, seconds: number) => {
    scroll.grab();
    for (let t = FRAME; t <= seconds + 1e-9; t += FRAME) {
      scroll.drag((dx * t) / seconds);
      scroll.step(FRAME);
    }
    scroll.release();
  };
  return { scroll, wait, swipe };
}
const near = (got: number, want: number) => assert.ok(Math.abs(got - want) < 0.05, `at ${got}, not ${want}`);

test('the wall follows the finger', () => {
  const { scroll, wait } = wall(0);
  scroll.grab();
  scroll.drag(-6);
  wait(0.3);
  near(scroll.x, 6);
});

test('a flick coasts on, and a slow drag stays about where it was let go', () => {
  const quick = wall(0), slow = wall(0);
  quick.swipe(-4, 0.1);
  quick.wait(2);
  assert.ok(quick.scroll.x > 8, `the flick only got to ${quick.scroll.x}`);
  slow.swipe(-4, 2);
  slow.wait(2);
  assert.ok(slow.scroll.x > 3.5 && slow.scroll.x < 5, `the drag got to ${slow.scroll.x}`);
});

test('with steps it stops at a lane, and a small flick is enough for the next one', () => {
  const { scroll, wait, swipe } = wall(5);
  swipe(-1.5, 0.08);
  wait(2);
  near(scroll.x, Math.round(scroll.x / 5) * 5);
  assert.ok(scroll.x > 4);
  const at = scroll.x;
  swipe(-0.6, 0.6);
  wait(2);
  near(scroll.x, at);
});

test('past the end the wall gives a little and comes back', () => {
  const { scroll, wait } = wall(0);
  scroll.grab();
  scroll.drag(30);
  wait(0.5);
  assert.ok(scroll.x < -1 && scroll.x > -2.5, `it gave ${scroll.x}`);
  scroll.release();
  wait(2);
  near(scroll.x, 0);
});

test('the wheel stops at the ends', () => {
  const { scroll, wait } = wall(0);
  scroll.push(1000);
  wait(2);
  near(scroll.x, 40);
});

test('turning the screen keeps the same part in view', () => {
  const { scroll, wait } = wall(0);
  scroll.push(20);
  wait(2);
  scroll.bound(10, 30, 0);
  near(scroll.x, 20);
});

test('after the mouse wheel stops, it settles at a lane', () => {
  const { scroll, wait } = wall(5);
  for (let i = 0; i < 7; i++) {
    scroll.push(1);
    wait(0.05);
  }
  wait(2);
  near(scroll.x, 5);
});

test('one small turn of the mouse wheel at a time goes one lane at a time', () => {
  const { scroll, wait } = wall(5);
  for (const at of [5, 10]) {
    scroll.push(1);
    wait(2);
    near(scroll.x, at);
  }
  scroll.push(-1);
  wait(2);
  near(scroll.x, 5);
});

test('a nudge of the trackpad goes nowhere', () => {
  const { scroll, wait } = wall(5);
  for (let i = 0; i < 4; i++) {
    scroll.push(0.1);
    wait(0.3);
  }
  near(scroll.x, 0);
});

test('without lanes the mouse wheel stops anywhere', () => {
  const { scroll, wait } = wall(0);
  scroll.push(1);
  wait(2);
  near(scroll.x, 1);
});
