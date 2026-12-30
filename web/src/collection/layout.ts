import { CARD_H, CARD_W } from '../gl/card.ts';
import { MIDDLE, type Place } from '../home/layout.ts';
import { COLUMNS, PER_PAGE, ROWS } from './pages.ts';

// The binder in the size of the cards in it. Its origin is between the rings, at
// the depth of the pages.

/** A pocket, and the margins of a page: the strip with the holes, the outer edge, and top and bottom. */
export const CELL_W = 6.9, CELL_H = 9.4, STRIP = 1.7, OUTER = 0.45, RIM = 0.45;
export const PAGE_W = STRIP + COLUMNS * CELL_W + OUTER, PAGE_H = ROWS * CELL_H + 2 * RIM;
/** From the middle of the rings to the edge of a page. */
export const GUTTER = 0.35;
/** The covers and the spine: the spine's width while the binder is closed, and once it lies open. */
export const COVER_W = PAGE_W + 1, COVER_H = PAGE_H + 3.3, BOARD = 0.5, SPINE = 7.4, SPINE_OPEN = 3.4;
/** How much of an open cover shows beside its page. */
export const SIDE = SPINE_OPEN / 2 + COVER_W - GUTTER - PAGE_W;
/** How far the back cover is behind the pages. */
export const BELOW = 1.3;

/** The middle of a pocket on a page on the right, from the middle of the rings. On the left it's mirrored. */
export function pocketAt(i: number, isLeft: boolean) {
  const column = i % COLUMNS, x = GUTTER + (isLeft ? PAGE_W - OUTER - (column + 0.5) * CELL_W : STRIP + (column + 0.5) * CELL_W);
  return { x: isLeft ? -x : x, y: PAGE_H / 2 - RIM - (Math.floor(i / COLUMNS) + 0.5) * CELL_H };
}

/** The pocket under a point, which may miss its card by a little. */
export function pocketUnder(x: number, y: number, isLeft: boolean) {
  for (let i = 0; i < PER_PAGE; i++) {
    const at = pocketAt(i, isLeft);
    if (Math.abs(x - at.x) < CELL_W / 2 && Math.abs(y - at.y) < CELL_H / 2) return i;
  }
  return undefined;
}

export type ShelfLayout = {
  rows: 1 | 2;
  /** The size of a binder. */
  s: number;
  /** The middle of each spine. */
  spines: { x: number; y: number }[];
  /** The top of each board. */
  boards: number[];
  pitch: number;
};

/** Pixels that the corner takes, and how many bookcase boards are thick in world units. */
const CORNER = 78;
export const PLANK = 0.42;

type View = { w: number; h: number; px: number };
export const isWide = ({ w, h }: View) => w / h > 1.2;

/** Stands the binders on one board, or on two if the screen is tall. tabs is how many pixels those take at the bottom. */
export function layOutShelf(view: View, count: number, tabs: number): ShelfLayout {
  const { w, h, px } = view, rows = isWide(view) ? 1 : 2, perRow = Math.ceil(count / rows);
  const top = MIDDLE + h / 2 - CORNER / px, bottom = MIDDLE - h / 2 + (tabs + 14) / px, cell = (top - bottom) / rows;
  const s = Math.min((cell - PLANK) * 0.9 / COVER_H, (w * 0.95) / (perRow * SPINE * 1.05), 10 / COVER_H);
  // They stand a little apart if there is room.
  const pitch = Math.min((w * 0.94) / perRow, SPINE * s * 1.12), tall = COVER_H * s;
  // On a single board the binders are a little above the middle of the wall.
  const boards = Array.from({ length: rows }, (_, i) => (rows === 1 ? (top + bottom) / 2 - tall / 2 : top - cell * (i + 1) + PLANK));
  const spines = Array.from({ length: count }, (_, i) => ({ x: ((i % perRow) - (perRow - 1) / 2) * pitch, y: boards[Math.floor(i / perRow)] + tall / 2 }));
  return { rows, s, spines, boards, pitch };
}

export type BinderLayout = {
  isSpread: boolean;
  s: number;
  /** The middle of the rings while it's open. */
  x: number;
  y: number;
  /** How far the middle of the pages is above that of the covers, in the binder's own size. */
  raise: number;
  /** The arrows that turn a page, in the binder's own size: beside the pages, or below the only one of a tall screen. */
  arrows: { x: number; y: number }[];
  /** Where a card is held up. */
  near: Place;
  /** Where the words beside it start, halfway up its right edge. A tall screen has them above and below. */
  beside?: { x: number; y: number };
};

/** Pixels above the pages for how many cards there are, and for the words above and below a card that is held up, or only air if those are beside it. */
const COUNT = 112, NAME = 128, FACTS = 88, AIR = { above: 88, below: 28 };
export const NEAR_Z = 5;
/** What darkens everything behind that card is in front of the rings. */
export const VEIL_Z = 0.75;
const distanceOf = (view: View) => view.h / 2 / Math.tan((14 * Math.PI) / 180);

/** Makes the pages as large as they can be: two side by side on a wide screen, and one that fills a tall one. */
export function layOutBinder(view: View, tabs: number): BinderLayout {
  const { w, h, px } = view, isSpread = isWide(view);
  const top = MIDDLE + h / 2 - COUNT / px, bottom = MIDDLE - h / 2 + (tabs + 10) / px;
  const across = isSpread ? 2 * (SPINE_OPEN / 2 + COVER_W) + 0.6 : GUTTER + PAGE_W + 0.75;
  // A tall screen shows the page and what is below it.
  const raise = isSpread ? 0 : 0.8, upper = isSpread ? COVER_H / 2 : raise + PAGE_H / 2, lower = COVER_H / 2;
  const s = Math.min((top - bottom) / (upper + lower), w / across), x = isSpread ? 0 : -((GUTTER + PAGE_W) * s) / 2 + 0.12 * s, y = (top + bottom) / 2 - ((upper - lower) * s) / 2;
  const right = GUTTER + PAGE_W + (isSpread ? SIDE / 2 : -1), arrowY = isSpread ? 0 : (raise - PAGE_H / 2 - COVER_H / 2) / 2;
  const ceiling = MIDDLE + h / 2 - (isSpread ? AIR.above : NAME) / px, floor = MIDDLE - h / 2 + (tabs + (isSpread ? AIR.below : FACTS)) / px, shrink = (distanceOf(view) - NEAR_Z) / distanceOf(view);
  const size = Math.min((ceiling - floor) / CARD_H, (w * (isSpread ? 0.4 : 0.82)) / CARD_W, isSpread ? 1.25 : 1), level = (ceiling + floor) / 2;
  return {
    isSpread, s, x, y, raise, arrows: [isSpread ? -right : SPINE_OPEN / 2 + 1, right].map((at) => ({ x: at, y: arrowY })),
    near: { x: 0, y: MIDDLE + (level - MIDDLE) * shrink, s: size * shrink },
    beside: isSpread ? { x: (CARD_W * size) / 2, y: level } : undefined,
  };
}
