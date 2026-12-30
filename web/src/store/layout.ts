import { MIDDLE } from '../home/layout.ts';
import { PACK_H, PACK_W } from '../gl/size.ts';
import type { Place } from '../home/layout.ts';

/** The room above a pack for its price tag, in the pack's own size. */
export const TAG_ROOM = 3.1;
/** How close the pack comes that the player looks at. */
export const NEAR_Z = 5;

export type StoreLayout = {
  rows: 1 | 2;
  /** The size of a pack on its peg. */
  s: number;
  /** Between two pegs. */
  pitch: number;
  /** The height of the peg of each row. A pack hangs below it. */
  pegs: number[];
  /** What the middle of the screen can look at, from the first peg. */
  min: number;
  max: number;
  /** Where the pack that the player looks at is. */
  near: Place;
};

/** Pixels that words and buttons take: the corner, when the next ticket comes, and the buttons of a pack held near. */
const CORNER = 68, NEXT = 46, OFFER = 120;

/** How far the camera is from the packs. */
export const distanceOf = (view: { h: number }) => view.h / 2 / Math.tan((14 * Math.PI) / 180);

/**
 * Lays the pegs out, column by column, in as many rows as fit. view is in world
 * units, px is pixels per unit, and tabs is how many pixels they take at the bottom.
 */
export function layOutStore(view: { w: number; h: number; px: number }, count: number, tabs: number): StoreLayout {
  const { w, h, px } = view, rows = w * px >= 700 && h * px >= 560 ? 2 : 1;
  const top = MIDDLE + h / 2 - CORNER / px, bottom = MIDDLE - h / 2 + (NEXT + tabs) / px;
  const cell = (top - bottom) / rows, s = Math.min((cell * 0.95) / (PACK_H + TAG_ROOM), (w * 0.6) / PACK_W);
  const pitch = PACK_W * s * (rows === 1 ? 1.2 : 1.34);
  const pegs = Array.from({ length: rows }, (_, i) => top - cell * i - (cell - (PACK_H + TAG_ROOM) * s) / 2 - TAG_ROOM * s);

  // A single row stops with a pack in the middle. Two start with the first one at the side, or are centred if they fit.
  const length = (Math.ceil(count / rows) - 1) * pitch, side = rows === 1 ? w / 2 : pitch * 0.72;
  const isShort = length + 2 * side <= w;
  const [min, max] = rows === 1 ? [0, length] : isShort ? [length / 2, length / 2] : [w / 2 - side, length - w / 2 + side];

  const ceiling = MIDDLE + h / 2 - (CORNER + 6) / px, floor = MIDDLE - h / 2 + (OFFER + tabs) / px;
  // It is nearer to the camera, so it has to be smaller to fill the same part of the screen.
  const distance = distanceOf(view), shrink = (distance - NEAR_Z) / distance;
  return {
    rows, s, pitch, pegs, min, max,
    near: { x: 0, y: MIDDLE + ((ceiling + floor) / 2 - MIDDLE) * shrink, s: Math.min(((ceiling - floor) * 0.96) / PACK_H, (w * 0.78) / PACK_W, 1) * shrink },
  };
}
