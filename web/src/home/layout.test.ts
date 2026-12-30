import assert from 'node:assert/strict';
import { test } from 'node:test';
import { PACK_H, PACK_W, TRAVEL } from '../gl/size.ts';
import { SCREENS, overlap, viewOf } from '../screens.ts';
import { FAN, TORN, layOutHome, type Place } from './layout.ts';

for (const [name, [width, height, tabs, side = 0]] of Object.entries(SCREENS)) {
  // There is one for each set, and 11 sets in all.
  for (const piles of [0, 1, 2, 3, 4, 7, 12]) {
    for (const hasHalfOpen of [false, true]) {
      test(`${piles} piles${hasHalfOpen ? ' and half-open packs' : ''} fit on ${name}`, () => {
        const view = viewOf(width, height), { ball, piles: places, halfOpen, overflow } = layOutHome(view, piles, hasHalfOpen, tabs, side);
        assert.equal(places.length, Math.max(1, piles));
        const box = ({ x, y, s }: Place, grow = 1) => ({ l: x - (PACK_W * s * grow) / 2, r: x + (PACK_W * s * grow) / 2, b: y - (PACK_H * s) / 2, t: y + (PACK_H * s) / 2 });
        const open = ball.r * (1 + TRAVEL), halves = { l: ball.x - ball.r, r: ball.x + ball.r, b: ball.y - open, t: ball.y + open };
        const boxes = [halves, ...places.map((p) => box(p, 1.1)), ...(hasHalfOpen ? [box(halfOpen, 1 + (TORN - 1) * FAN)] : [])];
        boxes.forEach((a, i) => boxes.slice(i + 1).forEach((b) => assert.ok(!overlap(a, b), 'two things overlap')));
        const floor = 0.2 - view.h / 2 + tabs / view.px;
        for (const b of boxes) {
          assert.ok(b.l >= -view.w / 2 + side / view.px && b.r <= view.w / 2 + overflow, 'something sticks out at the side');
          assert.ok(b.t <= 0.2 + view.h / 2 - 64 / view.px, 'something is below the header');
        }
        for (const t of [ball.y + ball.r, ...boxes.slice(1).map((b) => b.t)]) assert.ok(t <= 0.2 + view.h / 2 - 96 / view.px, 'something covers the words above');
        assert.ok(ball.r * view.px >= 60, `the ball is only ${2 * ball.r * view.px} pixels wide`);
        // The name below a pack ends 36 pixels down.
        for (const b of boxes.slice(1)) assert.ok((b.b - floor) * view.px >= 36, 'a name has no room');
        // The longest word of a set's name takes about 70 pixels.
        if (height > width) places.forEach((a, i) => places.slice(i + 1).forEach((b) => assert.ok(a.y !== b.y || Math.abs(a.x - b.x) * view.px >= 70, 'two names run into each other')));
        // A finger needs about 44 pixels.
        if (piles <= 3) assert.ok(PACK_W * places[0].s * view.px >= 44, `a pack is only ${PACK_W * places[0].s * view.px} pixels wide`);
      });
    }
  }
}
