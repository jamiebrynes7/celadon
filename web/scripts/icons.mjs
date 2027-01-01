// Draws the icons in public/ that aren't SVG: the tab's from
// public/favicon.svg, the home screen's and the manifest's from
// icons/home-screen.svg. The iPhone app's comes from that too.
// The maintainer chose the drawings: see docs/decisions/2026-12-30-icon.md.
// To make them again after changing a drawing, in web:
//   node scripts/icons.mjs
import { execFileSync } from 'node:child_process';
import { readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const file = (path) => fileURLToPath(new URL(`../${path}`, import.meta.url));
const draw = (svg, size) => execFileSync('resvg', ['-w', size, '-h', size, '--resources-dir', file('.'), '-', '-c'], { input: svg });
const png = (drawing, size) => draw(readFileSync(file(drawing)), size);

// A system may cut a maskable icon to any shape that holds a circle of 80% of
// its width, so the pin and its shadow have to fit into that.
function maskable(drawing) {
  const svg = readFileSync(file(drawing), 'utf8'), size = 'scale(1.02)';
  if (!svg.includes(size)) throw new Error(`${drawing} has no ${size} to change`);
  return svg.replace(size, 'scale(.92)');
}

// An ICO is a header and an entry of 16 bytes per image, then the images.
function ico(sizes, images) {
  const header = Buffer.alloc(6 + 16 * sizes.length);
  header.writeUInt16LE(1, 2); // an icon, not a cursor
  header.writeUInt16LE(sizes.length, 4);
  let offset = header.length;
  sizes.forEach((size, i) => {
    const entry = 6 + 16 * i;
    header.writeUInt8(size, entry);
    header.writeUInt8(size, entry + 1);
    header.writeUInt16LE(1, entry + 4); // colour planes
    header.writeUInt16LE(32, entry + 6); // bits per pixel
    header.writeUInt32LE(images[i].length, entry + 8);
    header.writeUInt32LE(offset, entry + 12);
    offset += images[i].length;
  });
  return Buffer.concat([header, ...images]);
}

const tab = 'public/favicon.svg';
// The page's link names only 32x32 on purpose: see docs/decisions/2026-12-30-icon.md.
const sizes = [16, 32, 48];
writeFileSync(file('public/favicon.ico'), ico(sizes, sizes.map((size) => png(tab, size))));
writeFileSync(file('public/favicon-96.png'), png(tab, 96));
const home = 'icons/home-screen.svg';
writeFileSync(file('public/apple-touch-icon.png'), png(home, 180));
for (const size of [192, 512]) writeFileSync(file(`public/icon-${size}.png`), png(home, size));
writeFileSync(file('public/icon-maskable-512.png'), draw(maskable(home), 512));
writeFileSync(file('../ios/App/Assets.xcassets/AppIcon.appiconset/icon.png'), png(home, 1024));
// An app can't show its own icon, so its first screen has a copy.
writeFileSync(file('../ios/App/Assets.xcassets/icon.imageset/icon.png'), png(home, 360));
