import * as THREE from 'three';
import type { Pocket } from '../api.ts';
import { FONT } from '../font.ts';
import { CARD_H, CARD_W } from '../gl/card.ts';
import { paintPlainCard, write } from '../gl/plain.ts';
import { CELL_H, CELL_W, OUTER, PAGE_H, PAGE_W, RIM, STRIP } from './layout.ts';
import { COLUMNS } from './pages.ts';
import { loadPicture } from './picture.ts';
import { rarityPath } from './rarity.ts';

/** The width of a page's picture in pixels. The small pictures of cards are about as wide as they are drawn on it. */
const WIDTH = 1080;
const K = WIDTH / PAGE_W;

/** What the pockets are lined with. The leaf's shader has the same colour. */
export const BACKING = '#171d25';

export type PageArt = {
  map: THREE.Texture;
  /** Where the foil shows, if there is a holo on the page. */
  mask?: THREE.Texture;
  /** Whether a picture didn't load. */
  isPartial: boolean;
};

/** One page as a picture, so that its nine cards cost no more to draw than one. */
export async function paintPage(pockets: Pocket[], isLeft: boolean): Promise<PageArt> {
  const pictures = await Promise.all(pockets.map(({ owned }) => (owned ? Promise.all([loadPicture(owned.small), loadPicture(owned.mask)]) : [])));
  const isPartial = pockets.some(({ owned }, i) => !!owned && (!!owned.small && !pictures[i][0] || !!owned.mask && !pictures[i][1]));
  const map = paint(WIDTH, (c) => {
    drawSheet(c, isLeft);
    pockets.forEach((pocket, i) => {
      const x = left(i, isLeft), y = top(i);
      if (pocket.owned) drawCard(c, x, y, { ...pocket, type: pocket.owned.type }, pictures[i][0], pocket.owned.isNew);
      else drawPrint(c, x, y, pocket);
    });
  });
  map.colorSpace = THREE.SRGBColorSpace;

  // Foil on a plain card would shine around a Pokémon that isn't there.
  if (!pictures.some(([picture, mask]) => picture && mask)) return { map, isPartial };
  const mask = paint(WIDTH / 2, (c) => {
    c.scale(0.5, 0.5);
    pictures.forEach(([picture, foil], i) => { if (picture && foil) c.drawImage(foil, left(i, isLeft), top(i), CARD_W * K, CARD_H * K); });
  });
  return { map, mask, isPartial };
}

/** The top left corner of a card, in pixels. */
const left = (i: number, isLeft: boolean) => ((isLeft ? OUTER : STRIP) + (i % COLUMNS) * CELL_W + (CELL_W - CARD_W) / 2) * K;
const top = (i: number) => (RIM + Math.floor(i / COLUMNS) * CELL_H + (CELL_H - CARD_H) / 2) * K;

function paint(width: number, draw: (c: CanvasRenderingContext2D) => void) {
  const canvas = document.createElement('canvas');
  canvas.width = width;
  canvas.height = Math.round((width * PAGE_H) / PAGE_W);
  const c = canvas.getContext('2d')!;
  draw(c);
  const texture = new THREE.CanvasTexture(canvas);
  texture.anisotropy = 8;
  return texture;
}

function drawSheet(c: CanvasRenderingContext2D, isLeft: boolean) {
  c.fillStyle = BACKING;
  c.fillRect(0, 0, c.canvas.width, c.canvas.height);
  const x = (isLeft ? PAGE_W - STRIP / 2 : STRIP / 2) * K;
  for (const y of HOLES) {
    const at = (PAGE_H / 2 - y) * K;
    c.beginPath();
    c.arc(x, at, 0.42 * K, 0, Math.PI * 2);
    c.fillStyle = '#05080b';
    c.fill();
    c.strokeStyle = '#3a4552';
    c.lineWidth = 0.09 * K;
    c.stroke();
  }
}

/** The heights of the rings, from the middle of the page. */
export const HOLES = [PAGE_H * 0.36, 0, -PAGE_H * 0.36];

const CORNER = 0.3 * K;

function drawCard(c: CanvasRenderingContext2D, x: number, y: number, card: Pocket & { type: string }, picture: HTMLImageElement | undefined, isNew: boolean) {
  const w = CARD_W * K, h = CARD_H * K, shape = new Path2D();
  shape.roundRect(x, y, w, h, CORNER);
  c.save();
  c.shadowColor = isNew ? '#ffc94d' : '#000c';
  c.shadowBlur = (isNew ? 0.5 : 0.22) * K;
  c.shadowOffsetY = isNew ? 0 : 0.06 * K;
  c.fillStyle = isNew ? '#ffdf8a' : '#000';
  // Twice, because a single blurred shadow is faint right at the edge.
  for (let n = isNew ? 3 : 1; n > 0; n--) c.fill(shape);
  c.restore();
  c.save();
  c.clip(shape);
  if (picture) c.drawImage(picture, x, y, w, h);
  else {
    c.translate(x, y);
    c.scale(w / 600, h / 825);
    paintPlainCard(c, card);
  }
  c.restore();
  if (!isNew) return;
  c.strokeStyle = '#ffe9a8d0';
  c.lineWidth = 0.07 * K;
  c.stroke(shape);
}

/** What the backing says about a card that isn't there. */
function drawPrint(c: CanvasRenderingContext2D, x: number, y: number, { number, name, rarity }: Pocket) {
  const w = CARD_W * K, h = CARD_H * K, ink = '#8fa3b5';
  c.save();
  c.translate(x, y);
  c.beginPath();
  c.roundRect(0, 0, w, h, CORNER);
  c.fillStyle = '#10151b';
  c.fill();
  c.globalAlpha = 0.17;
  c.strokeStyle = c.fillStyle = ink;
  c.lineWidth = 2;
  c.stroke();
  c.globalAlpha = 0.5;
  write(c, name, w / 2, h * 0.5, 36, w * 0.84);
  c.font = `600 38px ${FONT}`;
  c.textBaseline = 'alphabetic';
  c.textAlign = 'left';
  c.fillText(number, w * 0.09, h * 0.93);
  c.translate(w * 0.91 - 36, h * 0.93 - 32);
  c.scale(36 / 24, 36 / 24);
  c.fill(new Path2D(rarityPath(rarity)));
  c.restore();
}
