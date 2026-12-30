import assert from 'node:assert/strict';
import { test } from 'node:test';
import { PACK_H, PACK_W } from '../gl/size.ts';
import { SCREENS, viewOf } from '../screens.ts';
import { NEAR_Z, TAG_ROOM, distanceOf, layOutStore } from './layout.ts';

for (const [name, [width, height, tabs]] of Object.entries(SCREENS)) {
  test(`the store fits on ${name}`, () => {
    const view = viewOf(width, height), { rows, s, pitch, pegs, min, max, near } = layOutStore(view, 11, tabs);
    const above = (y: number) => (0.2 + view.h / 2 - y) * view.px, below = (y: number) => (y - 0.2 + view.h / 2) * view.px;
    assert.equal(rows, ['iPad', 'iPad on its side', 'square window', 'laptop', 'wide window'].includes(name) ? 2 : 1);
    assert.equal(pegs.length, rows);
    assert.ok(above(pegs[0] + TAG_ROOM * s) >= 62, 'a price tag covers the corner');
    assert.ok(below(pegs[rows - 1] - PACK_H * s) >= tabs + 40, 'a pack covers when the next ticket comes');
    if (rows === 2) assert.ok(pegs[0] - PACK_H * s > pegs[1] + TAG_ROOM * s, 'the rows overlap');
    assert.ok(pitch > PACK_W * s * 1.15, 'the packs touch');

    // Every peg can be brought into view.
    const last = (Math.ceil(11 / rows) - 1) * pitch, half = view.w / 2 - (PACK_W * s) / 2;
    assert.ok(min <= max && -min >= -half - 1e-9 && last - max <= half + 1e-9, 'a pack at the end is cut off');

    const grown = distanceOf(view) / (distanceOf(view) - NEAR_Z), middle = 0.2 + (near.y - 0.2) * grown, tall = PACK_H * near.s * grown;
    assert.ok(above(middle + tall / 2) >= 62, 'the pack held near covers the corner');
    assert.ok(below(middle - tall / 2) >= tabs + 112, 'the pack held near covers the buttons');
    assert.ok(PACK_W * near.s * grown <= view.w * 0.8);
  });
}

test('a few pegs on a wide screen are in the middle and stay there', () => {
  const { min, max, pitch } = layOutStore(viewOf(2200, 900), 4, 0);
  assert.deepEqual([min, max], [pitch / 2, pitch / 2]);
});
