// Only for tests.

/** The width and height of some screens, how much the tabs or the home bar take at their bottom, and how much the notch takes at the sides. */
export const SCREENS: Record<string, [number, number, number, number?]> = {
  'iPhone SE': [375, 667, 55], 'iPhone 16': [393, 660, 55], 'large iPhone': [440, 956, 89], 'iPhone on its side': [852, 330, 0],
  'iPad': [820, 1106, 55], 'iPad on its side': [1180, 746, 0], 'square window': [900, 900, 55], 'app on an iPhone': [402, 812, 89], 'app on an iPhone on its side': [874, 402, 20, 62],
  'laptop': [1280, 800, 0], 'wide window': [2200, 900, 0],
};

/** What World.resize makes of a screen of this many pixels. */
export function viewOf(width: number, height: number) {
  const aspect = width / height, h = Math.max(15.6, 8.9 / aspect);
  return { h, w: h * aspect, px: height / h };
}

type Box = { l: number; r: number; b: number; t: number };

export const overlap = (a: Box, b: Box) => a.r > b.l && b.r > a.l && a.t > b.b && b.t > a.b;
