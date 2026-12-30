import assert from 'node:assert/strict';
import { beforeEach, mock, test } from 'node:test';
import { Updates, buildOf } from './updates.ts';

const page = (build: string) => `<!doctype html><script type="module" crossorigin src="/assets/index-${build}.js"></script><link rel="stylesheet" crossorigin href="/assets/index-CzbIsXvX.css">`;
const OLD = 'iwL-tfJZ', NEW = 'B_kd93Qa';

let answer: string | Error, isQuiet: boolean, isVisible: boolean, asked: number, reloads: number, stalls: boolean, kept: Map<string, string>, whileAsking: () => void;

beforeEach(() => {
  mock.timers.reset();
  mock.timers.enable({ apis: ['setInterval', 'Date'], now: 0 });
  mock.method(console, 'warn', () => {});
  answer = page(NEW);
  isQuiet = isVisible = true;
  asked = reloads = 0;
  stalls = false;
  kept = new Map();
  whileAsking = () => {};
});

const notes = () => ({ getItem: (key: string) => kept.get(key) ?? null, setItem: (key: string, value: string) => void kept.set(key, value) });

function load(build: string | undefined = buildOf(page(OLD)), keep = notes) {
  return new Updates({
    build,
    ask: async () => {
      asked++;
      whileAsking();
      if (answer instanceof Error) throw answer;
      return answer;
    },
    isVisible: () => isVisible,
    isQuiet: () => isQuiet,
    notes: keep,
    reload: () => {
      reloads++;
      return stalls ? Promise.reject(new Error('stalled')) : new Promise(() => {});
    },
  });
}

async function pass(seconds: number) {
  for (let i = 0; i < seconds; i++) {
    mock.timers.tick(1000);
    for (let j = 0; j < 5; j++) await Promise.resolve();
  }
}

test('a build is known by its script and its style', () => {
  assert.equal(buildOf(page(OLD)), '/assets/index-CzbIsXvX.css /assets/index-iwL-tfJZ.js');
  assert.notEqual(buildOf(page(OLD)), buildOf(page(OLD).replace('CzbIsXvX', 'DzbIsXvX')));
  // As the browser writes it, with the attributes in its own way and the other scripts that it fetches early.
  assert.equal(buildOf(`<html><link href="/assets/index-CzbIsXvX.css"><script crossorigin="" src="/assets/index-iwL-tfJZ.js"></script><link rel="modulepreload" href="/assets/game-DyufHjpj.js">`), buildOf(page(OLD)));
  for (const odd of ['', '<h1>502 Bad Gateway</h1>', '<script src="/src/main.ts"></script>', '<link href="/assets/index-CzbIsXvX.css">', '<script src="/assets/index-iwL-tfJZ.js"></script>', '{"error":"no"}']) assert.equal(buildOf(odd), undefined);
});

test('a page that comes back after a deployment reloads at once', async () => {
  const updates = load();
  await pass(60);
  assert.deepEqual([asked, reloads], [0, 0]);
  updates.look();
  for (let i = 0; i < 5; i++) await Promise.resolve();
  assert.deepEqual([asked, reloads], [1, 1]);
  await pass(60);
  assert.deepEqual([asked, reloads], [1, 1]);
});

test('the same build is asked for once per look', async () => {
  answer = page(OLD);
  const updates = load();
  await pass(10);
  updates.look();
  await pass(60);
  assert.deepEqual([asked, reloads], [1, 0]);
  updates.look();
  await pass(60);
  assert.deepEqual([asked, reloads], [2, 0]);
});

test('it waits for the end of whatever is going on, and a little longer', async () => {
  isQuiet = false;
  const updates = load();
  await pass(10);
  updates.look();
  await pass(300);
  assert.deepEqual([asked, reloads], [0, 0]);
  isQuiet = true;
  await pass(3);
  isQuiet = false;
  await pass(1);
  isQuiet = true;
  await pass(4);
  assert.equal(reloads, 0);
  await pass(2);
  assert.equal(reloads, 1);
});

test('what ended just before the page is looked at counts too', async () => {
  isQuiet = false;
  const updates = load();
  await pass(10);
  isQuiet = true;
  await pass(2);
  updates.look();
  await pass(2);
  assert.equal(reloads, 0);
  await pass(2);
  assert.equal(reloads, 1);
});

test('something that begins while the server answers isn’t interrupted', async () => {
  const updates = load();
  await pass(10);
  whileAsking = () => { isQuiet = false; };
  updates.look();
  await pass(30);
  assert.deepEqual([asked, reloads], [1, 0]);
  whileAsking = () => {};
  isQuiet = true;
  await pass(6);
  assert.deepEqual([asked, reloads], [2, 1]);
});

test('a page that nobody sees neither asks nor reloads', async () => {
  const updates = load();
  await pass(10);
  whileAsking = () => { isVisible = false; };
  updates.look();
  await pass(30);
  assert.deepEqual([asked, reloads], [1, 0]);
  whileAsking = () => {};
  isVisible = true;
  updates.look();
  await pass(1);
  assert.equal(reloads, 1);
});

test('a server that can’t be reached is asked again, and never causes a reload', async () => {
  answer = new Error('down');
  const updates = load();
  await pass(10);
  updates.look();
  await pass(60);
  assert.equal(reloads, 0);
  assert.ok(asked >= 10 && asked <= 13, `asked ${asked} times`);
  answer = page(NEW);
  await pass(6);
  assert.equal(reloads, 1);
});

test('an answer that makes no sense is dropped', async () => {
  answer = '<h1>Welcome to the hotel’s network</h1>';
  const updates = load();
  await pass(10);
  updates.look();
  await pass(60);
  assert.deepEqual([asked, reloads], [1, 0]);
});

test('an answer that never matches causes one reload', async () => {
  for (let i = 0; i < 5; i++) {
    // The same old build again, as after a reload that didn't help.
    const updates = load();
    await pass(10);
    updates.look();
    await pass(10);
  }
  assert.equal(reloads, 1);
});

test('a reload that never arrived is tried again at the next look', async () => {
  stalls = true;
  const updates = load();
  await pass(10);
  updates.look();
  await pass(30);
  assert.deepEqual([asked, reloads], [1, 1]);
  updates.look();
  await pass(30);
  assert.deepEqual([asked, reloads], [2, 2]);
});

test('going back to an earlier build works, and so does going forward again', async () => {
  for (const [from, to] of [[OLD, NEW], [NEW, OLD], [OLD, NEW]]) {
    const updates = load(buildOf(page(from)));
    answer = page(to);
    await pass(10);
    updates.look();
    await pass(1);
  }
  assert.equal(reloads, 3);
});

test('without a place for its note it doesn’t reload', async () => {
  const updates = load(undefined, () => { throw new Error('refused'); });
  await pass(10);
  updates.look();
  await pass(10);
  assert.deepEqual([asked, reloads], [1, 0]);
});

test('a page without a build of its own never asks', async () => {
  const updates = load('');
  await pass(10);
  updates.look();
  await pass(10);
  assert.equal(asked, 0);
});
