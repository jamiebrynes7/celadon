import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';

const file = (path: string) => readFileSync(new URL(`../${path}`, import.meta.url));
type Icon = { src: string; sizes: string; type: string; purpose?: string };

test('the manifest names icons that are there, in the sizes that it says', () => {
  const { icons } = JSON.parse(file('public/manifest.webmanifest').toString()) as { icons: Icon[] };
  assert.deepEqual(icons.map(({ sizes, purpose }) => [sizes, purpose]), [['192x192', undefined], ['512x512', undefined], ['512x512', 'maskable']]);
  for (const { src, sizes, type } of icons) {
    const png = file(`public${src}`);
    // A PNG has its width and height behind its signature and the first chunk's length and name.
    assert.equal(type, 'image/png');
    assert.equal(png.subarray(1, 4).toString(), 'PNG');
    assert.equal(`${png.readUInt32BE(16)}x${png.readUInt32BE(20)}`, sizes, src);
  }
});

test('the page links the manifest after its icons', () => {
  const links = [...file('index.html').toString().matchAll(/<link rel="([\w-]+)" href="([^"]+)"/g)].map(([, rel, href]) => [rel, href]);
  assert.deepEqual(links, [['icon', '/favicon.ico'], ['icon', '/favicon-96.png'], ['icon', '/favicon.svg'], ['apple-touch-icon', '/apple-touch-icon.png'], ['manifest', '/manifest.webmanifest']]);
});
