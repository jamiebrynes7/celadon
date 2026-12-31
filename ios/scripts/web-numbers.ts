// Writes what the web game's own layout and timeline of the ball come to, for the Swift tests to compare the app's with.
//   node ios/scripts/web-numbers.ts           writes ios/Kit/Tests/GameTests/web-numbers.json
//   node ios/scripts/web-numbers.ts --check   fails if that is out of date
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { Catch, type Beat } from '../../web/src/home/catch.ts';
import { layOutHome } from '../../web/src/home/layout.ts';
import { SCREENS, viewOf } from '../../web/src/screens.ts';
import { root } from './demo.ts';

const file = join(root, 'ios/Kit/Tests/GameTests/web-numbers.json');
const round = (x: number) => Math.round(x * 1e5) / 1e5;
/** Frames in a second, and how many of them pass between two samples. With 60, some moments would fall right on a frame, and rounding would decide. */
const RATE = 59, EVERY = 6;

// The app is upright only.
const layouts = Object.entries(SCREENS).filter(([name, [w, h]]) => name.includes('iPhone') && h > w).flatMap(([screen, [width, height, tabs]]) =>
  [0, 1, 2, 3, 4, 7, 12].flatMap((piles) => [false, true].map((hasHalfOpen) => {
    const { ball, piles: places, halfOpen, packs, overflow, exit } = layOutHome(viewOf(width, height), piles, hasHalfOpen, tabs);
    return {
      screen, width, height, tabs, piles, hasHalfOpen,
      ball: [ball.x, ball.y, ball.r, ball.s].map(round), places: places.map(({ x, y, s }) => [x, y, s].map(round)),
      halfOpen: [halfOpen.x, halfOpen.y, halfOpen.s].map(round), packs: [packs.x, packs.y, packs.w, packs.h].map(round),
      overflow: round(overflow), exit: [exit.x, exit.y].map(round),
    };
  })));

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

const lines = (rows: unknown[]) => rows.map((row) => `    ${JSON.stringify(row)}`).join(',\n');
const numbers = `{\n  "layouts": [\n${lines(layouts)}\n  ],\n  "catches": [\n${lines(catches)}\n  ]\n}\n`;
if (!process.argv.includes('--check')) writeFileSync(file, numbers);
else if (readFileSync(file, 'utf8') !== numbers) {
  console.error('The web game’s numbers have changed. Run `node ios/scripts/web-numbers.ts`, and port the change to the app');
  process.exit(1);
}
