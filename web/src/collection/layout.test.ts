import assert from 'node:assert/strict';
import { test } from 'node:test';
import { CARD_H, CARD_W } from '../gl/card.ts';
import { SCREENS, viewOf } from '../screens.ts';
import { COVER_H, GUTTER, NEAR_Z, PAGE_H, PAGE_W, PLANK, SPINE, SPINE_OPEN, COVER_W, layOutBinder, layOutShelf, pocketAt, pocketUnder } from './layout.ts';

for (const [name, [width, height, tabs]] of Object.entries(SCREENS)) {
  const view = viewOf(width, height), isTall = width / height < 1.2;
  const above = (y: number) => (0.2 + view.h / 2 - y) * view.px, below = (y: number) => (y - 0.2 + view.h / 2) * view.px;

  test(`the shelf fits on ${name}`, () => {
    const { rows, s, spines, boards, pitch } = layOutShelf(view, 11, tabs), tall = COVER_H * s;
    assert.equal(rows, isTall ? 2 : 1);
    assert.ok(SPINE * s * view.px >= 38, 'a name is too small to read');
    assert.ok(pitch >= SPINE * s, 'the binders overlap');
    for (const { x, y } of spines) {
      assert.ok(Math.abs(x) + (SPINE * s) / 2 <= view.w / 2, 'a binder is cut off');
      assert.ok(above(y + tall / 2) >= 66 && below(y - tall / 2) >= tabs);
    }
    if (rows === 2) assert.ok(boards[0] - PLANK > boards[1] + tall, 'a board cuts through the binders below it');
  });

  test(`the open binder fits on ${name}`, () => {
    const { isSpread, s, x, y, near, beside, raise, arrows } = layOutBinder(view, tabs), upper = (isSpread ? COVER_H / 2 : raise + PAGE_H / 2) * s;
    assert.equal(isSpread, !isTall);
    assert.ok(above(y + upper) >= 108, 'the pages cover the number of cards');
    assert.ok(below(y - (COVER_H / 2) * s) >= tabs);
    for (const arrow of arrows) assert.ok((isSpread ? Math.abs(arrow.x) > GUTTER + PAGE_W + 0.5 : arrow.y < raise - PAGE_H / 2 - 0.5) && Math.abs(x + arrow.x * s) * view.px + 10 < width / 2, 'an arrow is on a card or cut off');
    const right = isSpread ? (SPINE_OPEN / 2 + COVER_W) * s : x + (GUTTER + PAGE_W) * s;
    assert.ok(right <= view.w / 2 && (isSpread || x - 0.35 * s >= -view.w / 2));

    const distance = view.h / 2 / Math.tan((14 * Math.PI) / 180), grown = distance / (distance - NEAR_Z);
    const middle = 0.2 + (near.y - 0.2) * grown, tall = CARD_H * near.s * grown;
    assert.ok(above(middle + tall / 2) >= (isTall ? 120 : 80) && below(middle - tall / 2) >= tabs + (isTall ? 80 : 20), 'the card held up covers its words');
    assert.ok(CARD_W * near.s * grown <= view.w * 0.83);
    if (beside) assert.ok(view.w / 2 - beside.x > view.w * 0.29, 'there is no room for the words beside the card');
    assert.equal(!beside, isTall);
  });
}

test('a pocket is where its card is, on either side', () => {
  for (const isLeft of [false, true]) {
    for (let i = 0; i < 9; i++) {
      const { x, y } = pocketAt(i, isLeft);
      assert.equal(pocketUnder(x, y, isLeft), i);
      assert.equal(x < 0, isLeft);
    }
    // The first card is at the top left, also of a page on the left.
    assert.ok(pocketAt(0, isLeft).x < pocketAt(1, isLeft).x && pocketAt(0, isLeft).y > pocketAt(3, isLeft).y);
  }
  assert.equal(pocketUnder(0, 0, false), undefined);
});
