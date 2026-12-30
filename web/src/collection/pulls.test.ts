import assert from 'node:assert/strict';
import { test } from 'node:test';
import { pulls } from './pulls.ts';

test('says when a card was pulled, on the same day wherever the player is', () => {
  assert.equal(pulls({ count: 1, firstOn: '2026-12-01' }), 'Pulled on 1 December 2026');
  assert.equal(pulls({ count: 3, firstOn: '2026-12-28' }), 'Pulled 3 times, first on 28 December 2026');
});
