import assert from 'node:assert/strict';
import { test } from 'node:test';
import { countdown } from './countdown.ts';

const at = (h: number, m: number, s = 0) => countdown(((h * 60 + m) * 60 + s) * 1000);

test('the countdown gets finer towards the end', () => {
  assert.equal(at(24, 0), 'Next ticket in 24 h');
  assert.equal(at(7, 12, 59), 'Next ticket in 7 h 12 min');
  assert.equal(at(7, 0, 59), 'Next ticket in 7 h');
  assert.equal(at(0, 59, 59), 'Next ticket in 59 min');
  assert.equal(at(0, 1), 'Next ticket in 1 min');
  assert.equal(at(0, 0, 59), 'Next ticket in 59 s');
  assert.equal(countdown(1), 'Next ticket in 1 s');
  assert.equal(countdown(0), 'The next ticket is on its way');
  assert.equal(countdown(-5000), 'The next ticket is on its way');
});
