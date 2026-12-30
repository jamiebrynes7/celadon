import assert from 'node:assert/strict';
import { beforeEach, test } from 'node:test';
import { Tilt } from './tilt.ts';

type Answer = 'granted' | 'denied' | undefined;

let asked: number, isFollowing: boolean, answer: Answer, kept: Map<string, string>;

beforeEach(() => {
  asked = 0;
  isFollowing = false;
  answer = 'granted';
  kept = new Map();
});

const notes = { getItem: (key: string) => kept.get(key) ?? null, setItem: (key: string, value: string) => void kept.set(key, value) };
const blocked = { getItem: () => { throw new Error('blocked'); }, setItem: () => { throw new Error('blocked'); } };

/** A launch of the app. */
const launch = ({ needsTap = true, isTouch = true, isAvailable = true, keep = notes as ConstructorParameters<typeof Tilt>[0]['notes'] } = {}) => new Tilt({
  motion: {
    needsTap, isAvailable,
    start: () => { isFollowing = true; },
    stop: () => { isFollowing = false; },
    ask: async () => {
      asked++;
      return answer;
    },
  },
  isTouch,
  notes: keep,
});
const settled = () => new Promise((done) => setTimeout(done));

test('an iPhone is only asked once something calls for it, and then it tilts', async () => {
  const tilt = launch();
  await settled();
  assert.deepEqual([asked, isFollowing], [0, false]);
  tilt.ask();
  assert.equal(asked, 1, 'later, the gesture would be over');
  assert.equal(isFollowing, false);
  await settled();
  assert.equal(isFollowing, true);
  tilt.ask();
  assert.equal(asked, 1);
});

test('nothing asks again while the player still reads the question', () => {
  const tilt = launch();
  tilt.ask();
  tilt.ask();
  assert.equal(asked, 1);
});

test('after a no, only the next launch asks again', async () => {
  answer = 'denied';
  const tilt = launch();
  let told = 0;
  tilt.onAnswer = () => { told++; };
  tilt.ask();
  await settled();
  assert.deepEqual([told, tilt.isDeclined, isFollowing], [1, true, false]);
  tilt.ask();
  tilt.turn(false);
  assert.equal(tilt.isDeclined, false, 'it is the player who has it off now');
  tilt.turn(true);
  assert.equal(asked, 1);
  assert.equal(isFollowing, false);
  launch().ask();
  assert.equal(asked, 2);
});

test('if iOS takes it for no gesture, the next one tries again', async () => {
  answer = undefined;
  const tilt = launch();
  tilt.ask();
  await settled();
  answer = 'granted';
  tilt.ask();
  await settled();
  assert.deepEqual([asked, isFollowing], [2, true]);
});

test('switched off, it stops at once and never asks, also after a restart', async () => {
  const tilt = launch();
  tilt.ask();
  await settled();
  tilt.turn(false);
  assert.equal(isFollowing, false);
  const next = launch();
  next.ask();
  await settled();
  assert.deepEqual([next.isOn, asked, isFollowing], [false, 1, false]);
});

test('switching it off before the answer comes keeps it off', async () => {
  const tilt = launch();
  tilt.ask();
  tilt.turn(false);
  await settled();
  assert.equal(isFollowing, false);
  tilt.turn(true);
  assert.deepEqual([asked, isFollowing], [1, true]);
});

test('switching it on asks right away', () => {
  kept.set('tilt', 'off');
  launch().turn(true);
  assert.equal(asked, 1);
  assert.equal(launch().isOn, true);
});

test('a device that needs no question tilts from the start, unless it is switched off', () => {
  const tilt = launch({ needsTap: false });
  assert.equal(isFollowing, true);
  tilt.turn(false);
  assert.equal(isFollowing, false);
  launch({ needsTap: false }).ask();
  assert.deepEqual([asked, isFollowing], [0, false]);
});

test('without a switch to turn it off, nothing asks', () => {
  for (const device of [{ isTouch: false }, { isAvailable: false }]) {
    const tilt = launch(device);
    assert.equal(tilt.hasSwitch, false);
    tilt.ask();
  }
  assert.equal(asked, 0);
});

test('if nothing can be kept, the switch works until the page closes', (t) => {
  t.mock.method(console, 'warn', () => {});
  const tilt = launch({ needsTap: false, keep: blocked });
  assert.deepEqual([tilt.isOn, isFollowing], [true, true]);
  tilt.turn(false);
  assert.deepEqual([tilt.isOn, isFollowing], [false, false]);
});
