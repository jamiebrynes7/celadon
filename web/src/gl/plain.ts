import * as THREE from 'three';
import type { CardInfo, WrapperInfo } from '../api.ts';
import { CELADON, typeColour } from '../colours.ts';
import { FONT } from '../font.ts';

// Stand-ins for images the server doesn't have yet.

/** A texture that was painted instead of loaded. */
export function draw(width: number, height: number, paint: (c: CanvasRenderingContext2D) => void) {
  const canvas = document.createElement('canvas');
  canvas.width = width;
  canvas.height = height;
  const context = canvas.getContext('2d');
  if (context) paint(context);
  const texture = new THREE.CanvasTexture(canvas);
  texture.colorSpace = THREE.SRGBColorSpace;
  texture.anisotropy = 4;
  return texture;
}

/** Writes text centred on (x, y), in as many lines as it takes. */
export function write(c: CanvasRenderingContext2D, text: string, x: number, y: number, size: number, width: number) {
  c.font = `600 ${size}px ${FONT}`;
  c.textAlign = 'center';
  c.textBaseline = 'middle';
  const lines: string[] = [];
  for (const word of text.split(' ')) {
    const longer = lines.length ? `${lines[lines.length - 1]} ${word}` : word;
    if (lines.length && c.measureText(longer).width <= width) lines[lines.length - 1] = longer;
    else lines.push(word);
  }
  lines.forEach((line, i) => c.fillText(line, x, y + (i - (lines.length - 1) / 2) * size * 1.15, width));
}

type Named = Pick<CardInfo, 'number' | 'name' | 'type'>;

export const plainCard = (card: Named) => draw(600, 825, (c) => paintPlainCard(c, card));

/** Fills 600 by 825. */
export function paintPlainCard(c: CanvasRenderingContext2D, card: Named) {
  c.fillStyle = '#e9cf5a';
  c.fillRect(0, 0, 600, 825);
  c.fillStyle = typeColour(card.type);
  c.fillRect(30, 30, 540, 765);
  c.fillStyle = '#ffffffe6';
  c.fillRect(66, 250, 468, 325);
  c.fillStyle = '#1c2430';
  write(c, card.name, 300, 385, 60, 430);
  write(c, card.number, 300, 520, 44, 430);
}

export const plainWrapper = (set: string, wrapper: WrapperInfo, side: 'front' | 'back') => draw(640, 1060, (c) => {
  const shade = c.createLinearGradient(0, 0, 640, 1060);
  shade.addColorStop(0, wrapper.tint);
  shade.addColorStop(1, '#141a2c');
  c.fillStyle = shade;
  c.fillRect(0, 0, 640, 1060);
  if (side === 'back') return;
  c.fillStyle = '#f4cf3a';
  write(c, set, 320, 430, 110, 560);
  c.fillStyle = '#ffffff';
  write(c, wrapper.name, 320, 620, 56, 560);
});

export const plainBack = () => draw(600, 825, (c) => {
  c.fillStyle = '#1d3f7a';
  c.fillRect(0, 0, 600, 825);
  c.fillStyle = CELADON;
  c.fillRect(34, 34, 532, 757);
  c.strokeStyle = '#ffffff40';
  c.lineWidth = 14;
  c.beginPath();
  c.arc(300, 412, 150, 0, Math.PI * 2);
  c.stroke();
});
