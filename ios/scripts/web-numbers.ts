// Writes what the web game's own layouts, timeline of the ball, list of coming sets, words of the sync and pages under a finger come to, for the Swift tests to compare the app's with.
//   node ios/scripts/web-numbers.ts           writes ios/Kit/Tests/GameTests/web-numbers.json
//   node ios/scripts/web-numbers.ts --check   fails if that is out of date
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { PAGE_H, PAGE_W, layOutBinder, layOutShelf } from '../../web/src/collection/layout.ts';
import { Turning } from '../../web/src/collection/turning.ts';
import { Catch, type Beat } from '../../web/src/home/catch.ts';
import { layOutHome } from '../../web/src/home/layout.ts';
import { SCREENS, viewOf } from '../../web/src/screens.ts';
import { syncWords } from '../../web/src/home/sync.ts';
import { comingAfter, inWords, setsAfter } from '../../web/src/store/coming.ts';
import { layOutStore } from '../../web/src/store/layout.ts';
import { root } from './demo.ts';

const file = join(root, 'ios/Kit/Tests/GameTests/web-numbers.json');
const round = (x: number) => Math.round(x * 1e5) / 1e5;
/** Frames in a second, and how many of them pass between two samples. With 60, some moments would fall right on a frame, and rounding would decide. */
const RATE = 59, EVERY = 6;

// The app is upright only.
const screens = Object.entries(SCREENS).filter(([name, [w, h]]) => name.includes('iPhone') && h > w);
const layouts = screens.flatMap(([screen, [width, height, tabs]]) =>
  [0, 1, 2, 3, 4, 7, 12].flatMap((piles) => [false, true].map((hasHalfOpen) => {
    const { ball, piles: places, halfOpen, packs, overflow, exit } = layOutHome(viewOf(width, height), piles, hasHalfOpen, tabs);
    return {
      screen, width, height, tabs, piles, hasHalfOpen,
      ball: [ball.x, ball.y, ball.r, ball.s].map(round), places: places.map(({ x, y, s }) => [x, y, s].map(round)),
      halfOpen: [halfOpen.x, halfOpen.y, halfOpen.s].map(round), packs: [packs.x, packs.y, packs.w, packs.h].map(round),
      overflow: round(overflow), exit: [exit.x, exit.y].map(round),
    };
  })));

const stores = screens.flatMap(([screen, [width, height, tabs]]) => [1, 2, 11].map((count) => {
  const { s, pitch, pegs, max, near } = layOutStore(viewOf(width, height), count, tabs);
  return { screen, width, height, tabs, count, s: round(s), pitch: round(pitch), peg: round(pegs[0]), length: round(max), near: [near.x, near.y, near.s].map(round) };
}));

/** What the store says of the sets that are still to come. The server knows some sets, of which the first ones are unlocked. */
const own = [['base1', 'Base Set'], ['base2', 'Jungle'], ['base3', 'Fossil']].map(([id, name]) => ({ id, name }));
const comings = [
  { known: own, unlocked: 1 }, { known: own, unlocked: 2 }, { known: own, unlocked: 3 },
  { known: [...own, setsAfter(own)[0]], unlocked: 4 }, { known: [...own, { id: 'new1', name: 'New' }], unlocked: 3 },
].map(({ known, unlocked }) => {
  const sets = known.map((set, i) => ({ set, seen: i + 3, needed: 32 })), lanes = known.slice(0, unlocked).map((set) => ({ set, lastPurchase: 0 }));
  const store = { nextPurchase: 1, coinPrice: 60, lanes };
  return { known, unlocked, sets: comingAfter({ store, sets }).map(({ set, condition }) => [set.id, set.name, inWords(condition)]) };
});

/** Seconds at which the server answers or refuses, and the player taps. */
type Case = { flight?: number; answers?: number; refuses?: number; taps?: number };
const cases: Case[] = [{ answers: 0 }, { flight: 0.5, answers: 0.8 }, { answers: 4.5 }, { answers: 0, taps: 1.3 }, { answers: 3, taps: 1.3 }, { refuses: 0.5 }, { refuses: 1.3 }, { refuses: 4 }];
const catches = (['catch', 'carryOn'] as const).flatMap((kind) => [false, true].flatMap((isCalm) => cases.map((c) => {
  const ball = new Catch(kind, isCalm, c.flight ?? 0), beats: [frame: number, beat: Beat][] = [], moments: number[][] = [];
  const at = (seconds?: number) => seconds === undefined ? -1 : Math.round(seconds * RATE);
  for (let i = 0; i < 6 * RATE && !ball.isOver && !ball.isLetOut; i++) {
    if (i === at(c.answers)) ball.answer();
    if (i === at(c.refuses)) ball.refuse();
    if (i === at(c.taps)) ball.skip();
    for (const beat of ball.step(1 / RATE)) beats.push([i, beat]);
    if (i % EVERY) continue;
    const { open, glow, drop, isInside, wobble, button, swell, cover } = ball.moment;
    moments.push([open, glow, drop, Number(isInside), wobble, button, swell, cover].map(round));
  }
  return { kind, isCalm, ...c, beats, moments };
})));

const shelves = screens.flatMap(([screen, [width, height, tabs]]) => [1, 2, 5, 11, 12].map((count) => {
  const { s, pitch, spines, boards } = layOutShelf(viewOf(width, height), count, tabs);
  return { screen, width, height, tabs, count, s: round(s), pitch: round(pitch), spines: spines.map(({ x, y }) => [x, y].map(round)), boards: boards.map(round) };
}));
const binders = screens.map(([screen, [width, height, tabs]]) => {
  const { s, x, y, raise, arrows, near } = layOutBinder(viewOf(width, height), tabs);
  return { screen, width, height, tabs, place: [s, x, y, raise].map(round), arrows: arrows.map((at) => [at.x, at.y].map(round)), near: [near.x, near.y, near.s].map(round) };
});

/** A finger that is put down at a height on the screen, and is moved sideways to each of these points within so many frames. */
type Stroke = { y: number; stops: [dx: number, frames: number][]; isCancelled?: boolean; wait: number };
const strokes: { name: string; page: number; strokes: Stroke[] }[] = [
  { name: 'a flick', page: 0, strokes: [{ y: 600, stops: [[-150, 7]], wait: 90 }] },
  { name: 'a slow nudge', page: 4, strokes: [{ y: 600, stops: [[-90, 60]], wait: 90 }] },
  { name: 'a slow drag far enough', page: 4, strokes: [{ y: 250, stops: [[-280, 50]], wait: 90 }] },
  { name: 'a flick back', page: 4, strokes: [{ y: 300, stops: [[150, 7]], wait: 90 }] },
  { name: 'a slow nudge back', page: 4, strokes: [{ y: 700, stops: [[90, 60]], wait: 90 }] },
  { name: 'there and back', page: 4, strokes: [{ y: 600, stops: [[-250, 20], [-20, 30]], wait: 90 }] },
  { name: 'past where it began', page: 4, strokes: [{ y: 600, stops: [[-200, 20], [150, 40]], wait: 90 }] },
  { name: 'a phone call', page: 4, strokes: [{ y: 600, stops: [[-300, 20]], isCancelled: true, wait: 90 }] },
  { name: 'held still', page: 4, strokes: [{ y: 180, stops: [[-200, 15], [-200, 60]], wait: 90 }] },
  { name: 'the last page', page: 11, strokes: [{ y: 600, stops: [[-330, 15], [-330, 30]], wait: 90 }] },
  { name: 'before the first', page: 0, strokes: [{ y: 600, stops: [[300, 15]], wait: 30 }] },
  { name: 'two in a row', page: 2, strokes: [{ y: 600, stops: [[-150, 7]], wait: 12 }, { y: 400, stops: [[-150, 7]], wait: 90 }] },
  { name: 'caught on its way', page: 2, strokes: [{ y: 600, stops: [[-150, 7]], wait: 12 }, { y: 400, stops: [[120, 12]], wait: 90 }] },
];
const [PAGES, WIDTH, HEIGHT, TABS, SLACK] = [12, 402, 812, 89, 8];
const turns = strokes.map(({ name, page, strokes }) => {
  const turning = new Turning(PAGES, PAGES - 1, page), view = viewOf(WIDTH, HEIGHT), { s, y, raise } = layOutBinder(view, TABS), moments: number[][][] = [], turned: number[] = [];
  let frame = 0;
  const step = () => {
    turning.step(1 / RATE);
    if (frame++ % EVERY) return;
    const [from, to] = turning.inView;
    moments.push([[from], ...turning.leaves.slice(from, to + 1).map(({ root, tip, twist }) => [root, tip.x, twist].map(round))]);
  };
  for (const { y: at, stops, isCancelled = false, wait } of strokes) {
    // As CollectionPhase.hold does it.
    const height = ((0.2 + view.h / 2 - at / view.px - y) / s - raise) / (PAGE_H / 2), grip = turning.grab(Math.min(1, Math.max(-1, height)));
    let dx = 0;
    for (const [to, frames] of stops) {
      const from = dx;
      for (let i = 1; i <= frames; i++) {
        dx = from + ((to - from) * i) / frames;
        if (Math.abs(dx) > SLACK) grip.drag((dx - Math.sign(dx) * SLACK) / view.px / (PAGE_W * s));
        step();
      }
    }
    grip.release(isCancelled);
    turned.push(turning.turned);
    for (let i = 0; i < wait; i++) step();
  }
  return { name, page, pages: PAGES, strokes: strokes.map((stroke) => ({ isCancelled: false, ...stroke })), turned, moments };
});

// The words are by the clock of the place, which is another one in CI.
const zone = process.env.TZ = 'Europe/London';
/** The states of web/src/home/sync.test.ts, and a check in the summer, when the clocks are ahead. */
const winter = Date.UTC(2026, 11, 29, 14, 5), summer = Date.UTC(2026, 6, 1, 8, 7), minutes = 60_000;
const syncs = [
  { isStale: false, syncedAt: winter, now: winter }, { isStale: false, syncedAt: winter, now: winter + (9 * 60 + 54) * minutes },
  { isStale: false, syncedAt: winter, now: winter + (9 * 60 + 55) * minutes }, { isStale: false, now: winter },
  { isStale: true, syncedAt: winter, now: winter + 24 * 60 * minutes }, { isStale: true, now: winter }, { isStale: false, syncedAt: summer, now: summer },
].map(({ now, ...sync }) => ({ zone, now, sync, ...syncWords(sync, now) }));

const lines = (rows: unknown[]) => rows.map((row) => `    ${JSON.stringify(row)}`).join(',\n');
const numbers = `{\n  "layouts": [\n${lines(layouts)}\n  ],\n  "stores": [\n${lines(stores)}\n  ],\n  "comings": [\n${lines(comings)}\n  ],\n  "catches": [\n${lines(catches)}\n  ],\n  "shelves": [\n${lines(shelves)}\n  ],\n  "binders": [\n${lines(binders)}\n  ],\n  "syncs": [\n${lines(syncs)}\n  ],\n  "turns": [\n${lines(turns)}\n  ]\n}\n`;
if (!process.argv.includes('--check')) writeFileSync(file, numbers);
else if (readFileSync(file, 'utf8') !== numbers) {
  console.error('The web game’s numbers have changed. Run `node ios/scripts/web-numbers.ts`, and port the change to the app');
  process.exit(1);
}
