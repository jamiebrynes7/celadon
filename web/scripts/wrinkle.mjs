// Draws the crumpled foil of the wrapper, as a normal map. It is made ahead of
// time because it costs a phone too much at load. To make it again:
//   node scripts/wrinkle.mjs > wrinkle.ppm
//   cwebp -q 88 -sharp_yuv wrinkle.ppm -o src/assets/wrinkle.webp
const W = 512, H = 848;

let seed = 7;
const random = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
const table = Array.from({ length: 256 }, random);
const lattice = (x, y) => table[(table[x & 255] * 255 + y * 57) & 255];
const noise = (x, y) => {
  const i = Math.floor(x), j = Math.floor(y), f = x - i, g = y - j, a = f * f * (3 - 2 * f), b = g * g * (3 - 2 * g);
  return (lattice(i, j) * (1 - a) + lattice(i + 1, j) * a) * (1 - b) + (lattice(i, j + 1) * (1 - a) + lattice(i + 1, j + 1) * a) * b;
};
const ridge = (x, y) => 1 - Math.abs(noise(x, y) * 2 - 1);

const height = new Float32Array(W * H);
for (let y = 0; y < H; y++) {
  for (let x = 0; x < W; x++) {
    const u = x / W, v = y / H, warp = noise(u * 5 + 9, v * 8) * 1.6;
    // Creases gather towards the crimps.
    const pull = Math.exp(-Math.min(v - 0.05, 0.95 - v) * 9);
    const creases = ridge(u * 3.2 + warp, v * 5 + warp) * 7 + ridge(u * 8 + warp * 2, v * 11 - warp) * 2.2 + noise(u * 30, v * 50) * 0.35;
    const crimped = v < 0.05 || v > 0.95;
    height[y * W + x] = crimped ? 1.1 * Math.sin(u * 40 * Math.PI * 2) : creases * 0.75 + pull * (ridge(u * 22 + warp, v * 2.5) * 5);
  }
}

const at = (x, y) => height[Math.min(H - 1, Math.max(0, y)) * W + Math.min(W - 1, Math.max(0, x))];
const pixels = Buffer.alloc(W * H * 3);
for (let y = 0; y < H; y++) {
  for (let x = 0; x < W; x++) {
    const dx = (at(x + 1, y) - at(x - 1, y)) / 2, dy = (at(x, y + 1) - at(x, y - 1)) / 2, length = Math.hypot(dx, dy, 1);
    pixels.set([-dx, dy, 1].map((n) => ((n / length) * 0.5 + 0.5) * 255), (y * W + x) * 3);
  }
}
process.stdout.write(`P6\n${W} ${H}\n255\n`);
process.stdout.write(pixels);
