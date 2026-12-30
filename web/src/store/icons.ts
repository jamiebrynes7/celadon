/** A picture of 24 by 24, from the bottom up. */
export type Icon = { path: string; fill: string; stroke?: string }[];

const GLINT = 'M12 5.6c.7 4 2.4 5.7 6.4 6.4-4 .7-5.7 2.4-6.4 6.4-.7-4-2.4-5.7-6.4-6.4 4-.7 5.7-2.4 6.4-6.4z';
const circle = (r: number) => `M${12 - r} 12a${r} ${r} 0 1 0 ${2 * r} 0a${r} ${r} 0 1 0 ${-2 * r} 0z`;

/** Celadon City's coin: a gold rim around green enamel, with a glint like those behind the packs. */
export const COIN: Icon = [
  { path: circle(11), fill: '#e2b32c', stroke: '#fff0a8' },
  { path: circle(7.8), fill: '#2f7a68', stroke: '#8a6410' },
  { path: GLINT, fill: '#ffe98a' },
];

/** A red ticket with a bite out of either side and a stub. */
export const TICKET: Icon = [
  { path: 'M2.5 5h19a1.5 1.5 0 0 1 1.5 1.5v3a2.5 2.5 0 0 0 0 5v3a1.5 1.5 0 0 1-1.5 1.5h-19a1.5 1.5 0 0 1-1.5-1.5v-3a2.5 2.5 0 0 0 0-5v-3a1.5 1.5 0 0 1 1.5-1.5z', fill: '#cf3f36', stroke: '#ffd0b8' },
  { path: 'M16.6 6.6h1.1v2h-1.1zM16.6 11h1.1v2h-1.1zM16.6 15.4h1.1v2h-1.1z', fill: '#ffe3d0' },
  { path: 'M9.6 7.4c.5 3 1.7 4.1 4.6 4.6-2.9.5-4.1 1.6-4.6 4.6-.5-3-1.7-4.1-4.6-4.6 2.9-.5 4.1-1.6 4.6-4.6z', fill: '#ffeeb0' },
];

/** A gear with eight teeth, of the foil at a pack's edges. */
export const GEAR: Icon = [{ path: gear(8, 10.8, 8.1, 3.4), fill: '#cfd8dc', stroke: '#7f8b93' }];

/** A gear's outline with a hole. The radii are those of the teeth, of the gaps and of the hole. */
function gear(teeth: number, outer: number, inner: number, hole: number) {
  const step = (Math.PI * 2) / teeth, at = (r: number, a: number) => `${(12 + r * Math.sin(a)).toFixed(2)} ${(12 - r * Math.cos(a)).toFixed(2)}`;
  const corners = Array.from({ length: teeth }, (_, i) => [[inner, -0.31], [outer, -0.2], [outer, 0.2], [inner, 0.31]].map(([r, part]) => at(r, (i + part) * step))).flat();
  return `M${corners.join('L')}zM${12 - hole} 12a${hole} ${hole} 0 1 0 ${2 * hole} 0a${hole} ${hole} 0 1 0 ${-2 * hole} 0z`;
}

export function svg(icon: Icon) {
  const NS = 'http://www.w3.org/2000/svg', root = document.createElementNS(NS, 'svg');
  root.setAttribute('viewBox', '0 0 24 24');
  root.setAttribute('class', 'icon');
  root.setAttribute('aria-hidden', 'true');
  root.append(...icon.map(({ path, fill, stroke }) => {
    const shape = document.createElementNS(NS, 'path');
    for (const [name, value] of Object.entries({ d: path, fill, stroke: stroke ?? 'none' })) shape.setAttribute(name, value);
    return shape;
  }));
  return root;
}
