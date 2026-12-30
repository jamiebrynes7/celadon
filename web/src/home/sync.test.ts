import assert from 'node:assert/strict';
import { test } from 'node:test';
import { lastChecked, syncWords } from './sync.ts';

test('the last check is told with its date once that is another day', () => {
  const syncedAt = new Date(2026, 11, 29, 14, 5).getTime(), after = (minutes: number) => lastChecked({ syncedAt }, syncedAt + minutes * 60_000);
  assert.equal(after(0), 'Last checked at 14:05');
  assert.equal(after(9 * 60 + 54), 'Last checked at 14:05');
  assert.equal(after(9 * 60 + 55), 'Last checked on 29 December at 14:05');
  assert.equal(lastChecked({}, syncedAt), 'Not checked yet');
});

test('a sync that stopped working is said plainly, with when it last worked', () => {
  const syncedAt = new Date(2026, 11, 29, 14, 5).getTime();
  assert.deepEqual(syncWords({ syncedAt, isStale: false }, syncedAt), { title: 'Todoist sync', checked: 'Last checked at 14:05' });
  assert.deepEqual(syncWords({ syncedAt, isStale: true }, syncedAt + 86_400_000), { title: 'Todoist sync isn’t working', checked: 'Last checked on 29 December at 14:05' });
  assert.deepEqual(syncWords({ isStale: true }, syncedAt), { title: 'Todoist sync isn’t working', checked: 'Not checked yet' });
});
