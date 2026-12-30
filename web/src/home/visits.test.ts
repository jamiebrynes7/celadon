import assert from 'node:assert/strict';
import { beforeEach, mock, test } from 'node:test';
import type { HomeInfo } from '../api.ts';
import { Visits } from './visits.ts';

let page: EventTarget & { visibilityState: string };
let isOpen: boolean, isDown: boolean, lateBy: number, asked: number, shown: number, failed: number, left: number, visits: Visits;
const MINUTE = 60_000;
/** How long a day is, by a server whose clock is an hour ahead. */
let day: number;
const AHEAD = 3_600_000;

beforeEach(() => {
  // A page of its own, without the listeners of the test before.
  page = Object.assign(new EventTarget(), { visibilityState: 'visible' });
  Object.assign(globalThis, { document: page, addEventListener: () => {} });
  mock.timers.reset();
  mock.timers.enable({ apis: ['setTimeout', 'setInterval', 'Date'], now: 0 });
  mock.method(console, 'error', () => {});
  day = MINUTE;
  isOpen = true;
  isDown = false;
  lateBy = 0;
  asked = shown = failed = 0;
  visits = new Visits({
    isOpen: () => isOpen,
    fetch: async () => {
      asked++;
      if (isDown) throw new Error('down');
      const now = Date.now(), days = Math.floor(Math.max(0, now - lateBy) / day) + 1;
      return { now: now + AHEAD, nextTicketAt: days * day + AHEAD } as HomeInfo;
    },
    show: () => { shown++; },
    fail: () => { failed++; },
    tick: (ms) => { left = ms; },
  });
});

async function pass(seconds: number) {
  for (let i = 0; i < seconds; i++) {
    mock.timers.tick(1000);
    for (let j = 0; j < 5; j++) await Promise.resolve();
  }
}

test('home asks once when the next ticket comes, by the server’s clock', async () => {
  await visits.refresh();
  assert.equal(left, day);
  await pass(59);
  assert.deepEqual([asked, left], [1, 1000]);
  await pass(3);
  assert.deepEqual([asked, shown], [2, 2]);
  assert.ok(left > 50_000);
});

test('when asking for the ticket fails it retries, and the countdown stays at its end', async () => {
  await visits.refresh();
  isDown = true;
  await pass(70);
  assert.ok(asked >= 2 && asked <= 4, `asked ${asked} times`);
  assert.equal(failed, asked - 1);
  assert.ok(left < 0);
  isDown = false;
  await pass(6);
  assert.equal(shown, 2);
  assert.ok(left > 0);
});

test('a late ticket is asked for until it is there', async () => {
  lateBy = 12_000;
  await visits.refresh();
  await pass(68);
  assert.ok(left < 0);
  assert.equal(asked, 3);
  await pass(10);
  assert.ok(left > 0);
  assert.ok(asked <= 5, `asked ${asked} times`);
});

test('nothing is asked during an opening, and coming home catches up', async () => {
  await visits.refresh();
  isOpen = false;
  await pass(90);
  assert.equal(asked, 1);
  isOpen = true;
  await visits.refresh();
  assert.deepEqual([asked, shown], [2, 2]);
  assert.ok(left > 0);
});

test('an open page asks for news every minute, unless nobody sees it', async () => {
  day = 60 * MINUTE;
  await visits.refresh();
  await pass(59);
  assert.equal(asked, 1);
  await pass(122);
  assert.deepEqual([asked, shown], [4, 4]);
  page.visibilityState = 'hidden';
  await pass(300);
  assert.equal(asked, 4);
});

test('the next ticket is asked for on time between two rounds of news', async () => {
  day = 90_000;
  await visits.refresh();
  await pass(89);
  assert.equal(asked, 2);
  await pass(2);
  assert.equal(asked, 3);
  assert.ok(left > 80_000);
});

test('looking at the page again refreshes home', async () => {
  await visits.refresh();
  page.visibilityState = 'hidden';
  page.dispatchEvent(new Event('visibilitychange'));
  assert.equal(asked, 1);
  page.visibilityState = 'visible';
  page.dispatchEvent(new Event('visibilitychange'));
  assert.equal(asked, 2);
});
