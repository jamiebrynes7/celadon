import assert from 'node:assert/strict';
import { test } from 'node:test';
import { enter } from './entrance.ts';

/** Opens an address, and returns the tab and the address afterwards. */
function open(href: string) {
  let now = href;
  const tab = enter({ href }, { state: null, replaceState: (_state, _title, url) => { now = String(url); } });
  return [tab, now];
}

test('a notification leads to the store, and a later reload to the packs', () => {
  const [tab, now] = open('https://celadon.example.com/?tab=store');
  assert.deepEqual([tab, now], ['store', 'https://celadon.example.com/']);
  assert.deepEqual(open(now), ['packs', now]);
});

test('anything else starts on Packs', () => {
  assert.deepEqual(open('https://celadon.example.com/?a=1'), ['packs', 'https://celadon.example.com/?a=1']);
  assert.deepEqual(open('https://celadon.example.com/?a=1&tab=attic'), ['packs', 'https://celadon.example.com/?a=1']);
});
