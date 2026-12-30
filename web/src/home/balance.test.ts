import assert from 'node:assert/strict';
import { beforeEach, test } from 'node:test';
import { Balance } from './balance.ts';

let now = 0, frames: ((now: number) => void)[] = [], calm = false;
const element = () => ({ textContent: '', hidden: true, animate() {} }) as unknown as HTMLElement;
let amount: HTMLElement, gain: HTMLElement, balance: Balance;

beforeEach(() => {
  now = 0;
  frames = [];
  calm = false;
  Object.assign(globalThis, { matchMedia: () => ({ matches: calm }), requestAnimationFrame: (frame: (now: number) => void) => frames.push(frame) });
  performance.now = () => now;
  [amount, gain] = [element(), element()];
  balance = new Balance(amount, gain);
  balance.show(61);
});

const shown = () => (gain.hidden ? amount.textContent : `${amount.textContent} ${gain.textContent}`);
function pass(ms: number) {
  for (const end = now + ms; now < end;) {
    now += 16;
    for (const frame of frames.splice(0)) frame(now);
  }
}

test('after a pack its coins are counted into the balance', () => {
  balance.countNext();
  balance.show(82);
  assert.equal(shown(), '61 +21');
  let sum = 0;
  while (!gain.hidden) {
    pass(16);
    if (!gain.hidden) assert.equal(sum = Number(amount.textContent) + Number(gain.textContent), 82);
  }
  assert.equal(sum, 82);
  assert.equal(shown(), '82');
  assert.equal(frames.length, 0);
});

test('other coins, and those after a pack without duplicates, are there at once', () => {
  balance.show(73);
  assert.equal(shown(), '73');
  balance.countNext();
  balance.show(73);
  balance.show(85);
  assert.equal(shown(), '85');
});

test('coins that come in during the count are added at its end', () => {
  balance.countNext();
  balance.show(82);
  pass(1000);
  balance.show(94);
  assert.match(shown()!, /\+/);
  pass(3000);
  assert.equal(shown(), '94');
});

test('a balance that turns out lower, or is spent, ends the count', () => {
  for (const lower of [61, 22]) {
    balance.countNext();
    balance.show(82);
    pass(1000);
    balance.show(lower);
    assert.equal(shown(), String(lower));
    pass(3000);
    assert.equal(shown(), String(lower));
  }
});

test('with less motion nothing is counted', () => {
  calm = true;
  balance.countNext();
  balance.show(82);
  assert.equal(shown(), '82');
});
