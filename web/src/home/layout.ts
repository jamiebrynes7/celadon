import { clamp } from '../easing.ts';
import { PACK_H, PACK_W, TRAVEL } from '../gl/size.ts';

/** The height of the middle of the screen. The camera looks from a little above the origin. */
export const MIDDLE = 0.2;
/** How far what is on a tab slides away for the next one, in widths of the screen, or in heights if it leaves downwards. */
export const AWAY = 1.8;

/** How far each half-open pack sticks out from behind the one before it, in widths. Up to TORN are shown. */
export const FAN = 0.22, TORN = 3;
const FANNED = 1 + (TORN - 1) * FAN;
/** The least room between two places, in widths of a pack, and the pixels that the name below a pack takes. */
const GAP = 0.22, NAME = 46;

export type Place = { x: number; y: number; /** How large a pack is there. */ s: number };

export type HomeLayout = {
  /** The ball, and how large a pack is that is held over it. */
  ball: Place & { r: number };
  /** One for each set. Without packs, the first is where they would be. */
  piles: Place[];
  /** The middle of the half-open packs. */
  halfOpen: Place;
  /** What all the packs take up. */
  packs: Region;
  /** How far the packs can be scrolled to the left, which is 0 if all of them fit. */
  overflow: number;
  /** Where new packs come from. */
  exit: { x: number; y: number };
};

type Region = { x: number; y: number; w: number; h: number };

/** Pixels that the header takes, and that and the words below it. */
const HEADER = 66, WORDS = 108;

/**
 * Places the ball in the middle, and the packs below it on a tall screen or to
 * its left on a wide one. view is in world units, px is pixels per unit, tabs
 * is how many pixels they take at the bottom, and side how many are lost at
 * the left and right, as to the notch of a phone on its side.
 */
export function layOutHome(view: { w: number; h: number; px: number }, piles: number, hasHalfOpen: boolean, tabs: number, side: number): HomeLayout {
  const { w, h, px } = view, wide = w / h > 1.2;
  // The names below the packs are part of their rows.
  const top = MIDDLE + h / 2 - WORDS / px, bottom = MIDDLE - h / 2 + (tabs + 8) / px, height = top - bottom;

  if (wide) {
    const ball = fitBall(view, bottom, 5.2), room = w / 2 - ball.r - 1.2 - side / px, packs = { x: -ball.r - 0.8 - room / 2, y: (top + bottom) / 2, w: room, h: height };
    return { ball, packs, ...shelve(packs, piles, hasHalfOpen, px), exit: { x: -w * 0.6, y: 0 } };
  }

  const shelf = clamp(height * 0.37, 3.4, 6.4), packs = { x: 0, y: bottom + shelf / 2, w: Math.min(w - 0.7, 15), h: shelf };
  return { ball: fitBall(view, bottom + shelf + 0.1, Math.min(w / 2 - 0.35, 5.2)), packs, ...lineUp(packs, piles, hasHalfOpen, px), exit: { x: 0, y: -shelf - 4 } };
}

/** Makes the ball as large as it can be. Its halves have to stay below the header when they open, and above floor. While it's shut there are words above it. */
function fitBall({ h, px }: { h: number; px: number }, floor: number, largest: number) {
  const header = MIDDLE + h / 2 - HEADER / px, words = MIDDLE + h / 2 - WORDS / px, open = 1 + TRAVEL;
  const r = Math.min((header - floor) / (2 * open), (words - floor) / (1 + open), largest);
  return { x: 0, y: (floor + open * r + Math.min(header - open * r, words - r)) / 2, r, s: (r * 1.36) / PACK_H };
}

const sum = (widths: number[]) => widths.reduce((a, b) => a + b, 0);
/** What each pile and the half-open packs take side by side, in widths of a pack. */
const widthsOf = (piles: number, hasHalfOpen: boolean): number[] => [...Array(Math.max(1, piles)).fill(1 + GAP), ...(hasHalfOpen ? [FANNED + GAP] : [])];
const split = (places: Place[], hasHalfOpen: boolean) => ({ piles: hasHalfOpen ? places.slice(0, -1) : places, halfOpen: places.at(hasHalfOpen ? -1 : 0)! });

/** Puts packs of size s side by side. What is left over goes between them, up to a point. If they are too wide, they start at the left edge. */
function sideBySide(widths: number[], region: Region, s: number, y: number): Place[] {
  const total = sum(widths) * PACK_W * s, unit = PACK_W * s * clamp(region.w / total, 1, 1.35);
  let left = region.x - Math.min(region.w, sum(widths) * unit) / 2;
  return widths.map((width) => {
    const x = left + (width * unit) / 2;
    left += width * unit;
    return { x, y, s };
  });
}

/** Puts everything in one row, which scrolls if it would only fit with much smaller packs. */
function lineUp(region: Region, piles: number, hasHalfOpen: boolean, px: number) {
  const widths = widthsOf(piles, hasHalfOpen), full = Math.min((region.h - NAME / px) / (PACK_H * 1.1), 0.46), fitting = region.w / (sum(widths) * PACK_W);
  const s = fitting < full * 0.85 ? full : Math.min(full, fitting);
  return { ...split(sideBySide(widths, region, s, region.y + NAME / px / 2), hasHalfOpen), overflow: Math.max(0, sum(widths) * PACK_W * s - region.w - 1e-6) };
}

/** Puts everything in as many rows as makes the packs largest. */
function shelve(region: Region, piles: number, hasHalfOpen: boolean, px: number) {
  const widths = widthsOf(piles, hasHalfOpen);
  let best = { s: 0, rows: [widths] };
  for (let n = 1; n <= widths.length; n++) {
    const perRow = Math.ceil(widths.length / n), rows: number[][] = [];
    for (let i = 0; i < widths.length; i += perRow) rows.push(widths.slice(i, i + perRow));
    const s = Math.min((region.h / rows.length - NAME / px) / (PACK_H * 1.1), region.w / Math.max(...rows.map(sum)) / PACK_W, 0.46);
    if (s > best.s + 1e-4) best = { s, rows };
  }
  const { s, rows } = best, tall = region.h / rows.length;
  const places = rows.flatMap((row, i) => sideBySide(row, region, s, region.y + region.h / 2 - tall * i - (tall - NAME / px) / 2));
  return { ...split(places, hasHalfOpen), overflow: 0 };
}
