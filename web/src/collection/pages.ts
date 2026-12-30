import { clamp } from '../easing.ts';

export const COLUMNS = 3, ROWS = 3, PER_PAGE = COLUMNS * ROWS;

export const pagesFor = (cards: number) => Math.ceil(cards / PER_PAGE);

/** A page and, on a wide screen, the one on its back. A page past the last one is empty. */
export type Sides = { front: number; back?: number };

/**
 * Which page is where. A wide screen shows two pages, the back of one leaf and
 * the front of the next, and before the first leaf the inside of the cover. A
 * tall screen has no room for the backs, so there every page has a leaf of its own.
 */
export class Binding {
  readonly pages: number;
  readonly isSpread: boolean;

  constructor(pages: number, isSpread: boolean) {
    this.pages = pages;
    this.isSpread = isSpread;
  }

  get leaves() {
    return this.isSpread ? Math.ceil(this.pages / 2) : this.pages;
  }

  /** How many leaves can be turned before there is nothing more to see. */
  get last() {
    return this.isSpread ? Math.floor(this.pages / 2) : this.pages - 1;
  }

  sidesOf(leaf: number): Sides {
    return this.isSpread ? { front: 2 * leaf, back: 2 * leaf + 1 } : { front: leaf };
  }

  /** The inverse of sidesOf. A back is on the left once its leaf is turned. */
  placeOf(page: number) {
    return this.isSpread ? { leaf: Math.floor(page / 2), isLeft: page % 2 === 1 } : { leaf: page, isLeft: false };
  }

  /** How many leaves to turn for a page to show. */
  turnedFor(page: number) {
    return clamp(this.isSpread ? Math.ceil(page / 2) : page, 0, this.last);
  }

  /** The pages that show once this many leaves are turned, from left to right. */
  showing(turned: number) {
    return (this.isSpread ? [2 * turned - 1, 2 * turned] : [turned]).filter((page) => page >= 0 && page < this.pages);
  }
}
