import * as THREE from 'three';
import { clamp } from '../easing.ts';
import { FONT } from '../font.ts';
import { draw, write } from '../gl/plain.ts';
import { COVER_H, COVER_W, SIDE, SPINE } from './layout.ts';
import { TICK } from './tick.ts';

const K = 40;
/** The gold of the letters on a binder. */
const GILT = '#ffe9a6';

/** What a spine says. A set that can't be opened has a grey one. */
export type SpineArt = { name: string; symbol?: HTMLImageElement; isOn: boolean };

/** The name runs down the spine, below the set's icon. */
export function drawSpine({ name, symbol, isOn }: SpineArt) {
  const w = SPINE * K, h = COVER_H * K;
  return draw(w, h, (c) => {
    const x = w / 2, y = h * 0.125;
    // A spine is a little round, and the lamp is above it.
    const round = c.createLinearGradient(0, 0, w, 0), fall = c.createLinearGradient(0, 0, 0, h);
    for (const [at, shade] of [[0, '#0009'], [0.16, '#0002'], [0.36, '#fff2'], [0.55, '#0000'], [0.84, '#0003'], [1, '#000a']] as const) round.addColorStop(at, shade);
    for (const [at, shade] of [[0, '#ffe9c42e'], [0.3, '#0000'], [1, '#0009']] as const) fall.addColorStop(at, shade);
    for (const light of [round, fall]) {
      c.fillStyle = light;
      c.fillRect(0, 0, w, h);
    }
    if (isOn) {
      // Two gilded lines, like those of a bound book.
      c.fillStyle = '#f2cc52';
      for (const at of [0.235, 0.752]) c.fillRect(0, h * at, w, 5);
    }
    if (symbol) {
      const size = Math.min((w * 0.7) / symbol.naturalWidth, (w * 0.56) / symbol.naturalHeight);
      const sw = symbol.naturalWidth * size, sh = symbol.naturalHeight * size;
      c.drawImage(symbol, x - sw / 2, y - sh / 2, sw, sh);
    } else if (isOn) drawBall(c, x, y, w * 0.27);

    c.translate(x, h * (isOn ? 0.493 : 0.5));
    c.rotate(Math.PI / 2);
    c.textAlign = 'center';
    c.textBaseline = 'middle';
    c.font = `700 ${isOn ? 132 : 108}px ${FONT}`;
    c.fillStyle = isOn ? GILT : '#262d34';
    c.fillText(name, 0, 6, h * (isOn ? 0.48 : 0.53));
  });
}

/** Base Set never had an icon, so its binder has a plain Poké Ball. */
function drawBall(c: CanvasRenderingContext2D, x: number, y: number, r: number) {
  const ink = '#101820';
  c.save();
  c.translate(x, y);
  c.beginPath();
  c.arc(0, 0, r + 7, 0, Math.PI * 2);
  c.fillStyle = '#ffffff';
  c.fill();
  c.beginPath();
  c.arc(0, 0, r, 0, Math.PI * 2);
  c.fillStyle = ink;
  c.fill();
  c.fillStyle = '#e2392f';
  c.beginPath();
  c.arc(0, 0, r * 0.88, Math.PI + 0.1, -0.1);
  c.fill();
  c.fillStyle = '#ffffff';
  c.beginPath();
  c.arc(0, 0, r * 0.88, 0.1, Math.PI - 0.1);
  c.fill();
  c.fillStyle = ink;
  c.beginPath();
  c.arc(0, 0, r * 0.34, 0, Math.PI * 2);
  c.fill();
  c.fillStyle = '#ffffff';
  c.beginPath();
  c.arc(0, 0, r * 0.21, 0, Math.PI * 2);
  c.fill();
  c.restore();
}

/** The front of the binder: the set's logo, or its icon and name in gold. */
export function drawCover(name: string, { logo, symbol }: { logo?: HTMLImageElement; symbol?: HTMLImageElement }) {
  const k = 34, w = COVER_W * k, h = COVER_H * k;
  return draw(w, h, (c) => {
    c.strokeStyle = '#f2cc52';
    c.lineWidth = 5;
    c.beginPath();
    c.roundRect(44, 44, w - 88, h - 88, 22);
    c.stroke();
    if (logo) {
      const lw = w * 0.8, lh = (lw * logo.naturalHeight) / logo.naturalWidth;
      c.shadowColor = '#0008';
      c.shadowBlur = 16;
      c.shadowOffsetY = 5;
      c.drawImage(logo, (w - lw) / 2, h * 0.4 - lh / 2, lw, lh);
    } else {
      if (symbol) {
        const stamp = stampOf(symbol, Math.round(w * 0.5));
        c.drawImage(stamp, (w - stamp.width) / 2, h * 0.36 - stamp.height / 2);
      }
      c.fillStyle = GILT;
      write(c, name, w / 2, h * (symbol ? 0.62 : 0.4), 130, w * 0.8);
    }
  });
}

/** An icon in gold. The dark parts of it are the drawing, and it is so small that its edges need sharpening. */
function stampOf(symbol: HTMLImageElement, width: number) {
  const canvas = document.createElement('canvas'), c = canvas.getContext('2d')!;
  canvas.width = width;
  canvas.height = Math.round((width * symbol.naturalHeight) / symbol.naturalWidth);
  c.imageSmoothingQuality = 'high';
  c.drawImage(symbol, 0, 0, canvas.width, canvas.height);
  const image = c.getImageData(0, 0, canvas.width, canvas.height), { data } = image;
  for (let i = 0; i < data.length; i += 4) {
    const ink = (data[i + 3] / 255) * (1 - (data[i] + data[i + 1] + data[i + 2]) / 765);
    data[i + 3] = 255 * clamp((ink - 0.5) * 5 + 0.5, 0, 1);
  }
  c.putImageData(image, 0, 0);
  c.globalCompositeOperation = 'source-in';
  c.fillStyle = GILT;
  c.fillRect(0, 0, canvas.width, canvas.height);
  return canvas;
}

/** The inside of the front cover: a darker lining with a pressed Poké Ball. */
export function drawLining() {
  const k = 24, w = COVER_W * k, h = COVER_H * k, side = SIDE * k, x = (w + side) / 2, y = h / 2, r = w * 0.2;
  return draw(w, h, (c) => {
    c.beginPath();
    // The outer edge is on the left, with room for an arrow.
    c.roundRect(side, 34, w - side - 16, h - 68, 14);
    c.fillStyle = '#04081099';
    c.fill();
    c.strokeStyle = '#ffffff1c';
    c.lineWidth = 2;
    c.stroke();
    const ball = new Path2D();
    ball.arc(x, y, r, 0, Math.PI * 2);
    ball.moveTo(x - r, y);
    ball.lineTo(x - r * 0.3, y);
    ball.moveTo(x + r * 0.3, y);
    ball.lineTo(x + r, y);
    ball.moveTo(x + r * 0.3, y);
    ball.arc(x, y, r * 0.3, 0, Math.PI * 2);
    c.lineWidth = 7;
    // What is pressed in has a dark upper edge and a light lower one.
    for (const [by, ink] of [[2, '#ffffff24'], [-1, '#00000070']] as const) {
      c.save();
      c.translate(0, by);
      c.strokeStyle = ink;
      c.stroke(ball);
      c.restore();
    }
  });
}

/** An arrow to the right that is pressed into the cover, which makes it a darker shade of its colour. */
export function drawArrow() {
  const size = 128;
  return draw(size, size, (c) => {
    const arrow = new Path2D('M46 24L84 64L46 104');
    c.lineCap = c.lineJoin = 'round';
    c.lineWidth = 17;
    c.save();
    c.translate(0, 4);
    c.strokeStyle = '#ffffff40';
    c.stroke(arrow);
    c.restore();
    // Otherwise the light edge would shine through.
    c.globalCompositeOperation = 'destination-out';
    c.stroke(arrow);
    c.globalCompositeOperation = 'source-over';
    c.strokeStyle = '#02061499';
    c.stroke(arrow);
  });
}

/** The green tick over a complete binder. */
export function drawTick() {
  const size = 128;
  return draw(size, size, (c) => {
    c.scale(size / 24, size / 24);
    c.lineCap = c.lineJoin = 'round';
    for (const [width, ink] of [[7.4, '#06180fe0'], [4, '#45e08a']] as const) {
      c.lineWidth = width;
      c.strokeStyle = ink;
      c.stroke(new Path2D(TICK));
    }
  });
}

/** The fine grain of a vinyl cover, as heights. */
export function drawGrain() {
  const size = 256, data = new Uint8Array(size * size * 4);
  for (let i = 0; i < data.length; i += 4) data.fill(150 + Math.random() * 105, i, i + 4);
  const texture = new THREE.DataTexture(data, size, size);
  texture.wrapS = texture.wrapT = THREE.RepeatWrapping;
  texture.magFilter = THREE.LinearFilter;
  texture.minFilter = THREE.LinearMipmapLinearFilter;
  texture.generateMipmaps = true;
  texture.repeat.set(0.35, 0.35);
  texture.needsUpdate = true;
  return texture;
}
