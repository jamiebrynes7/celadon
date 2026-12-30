import type { Rarity } from '../api.ts';

const star = (x: number, y: number, r: number) => `${Array.from({ length: 10 }, (_, i) => {
  const a = (i * Math.PI) / 5, d = i % 2 ? r * 0.42 : r;
  return `${i ? 'L' : 'M'}${(x + Math.sin(a) * d).toFixed(2)} ${(y - Math.cos(a) * d).toFixed(2)}`;
}).join('')}z`;
/** A four-pointed glint. */
const glint = (x: number, y: number, r: number) => `M${x} ${y - r}Q${x} ${y} ${x + r} ${y}Q${x} ${y} ${x} ${y + r}Q${x} ${y} ${x - r} ${y}Q${x} ${y} ${x} ${y - r}z`;
const RARE = star(12, 12.8, 10);
const SHINY = star(10, 14, 9) + glint(20, 5, 4.4);

/** The signs that are printed on the cards, in a square of 24. The cards don't tell holos from other rares, and energies have none. */
const SYMBOLS: Record<Rarity, string> = {
  Common: 'M3.5 12a8.5 8.5 0 1 0 17 0a8.5 8.5 0 1 0 -17 0z',
  Uncommon: 'M12 1.5L22.5 12L12 22.5L1.5 12z',
  Rare: RARE,
  'Rare Holo': SHINY,
  'Rare Secret': SHINY,
  'Rare Shining': SHINY,
  'Basic Energy': 'M13.8 1.5L4.5 13.6h5.9L8.8 22.5L19.5 9.6h-6.3z',
};

export const rarityPath = (rarity: Rarity) => SYMBOLS[rarity];
