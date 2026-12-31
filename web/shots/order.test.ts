import assert from 'node:assert/strict';
import test from 'node:test';
import { UsageError, fileNames, isPictureOf, parse, usage } from './order.ts';
import { scenes } from './scenes.ts';

const phone = { size: 'iphone', isFlat: false } as const, flatDesktop = { size: 'desktop', isFlat: true } as const;

test('every scene has a name of its own that suits a file, and says what it shows', () => {
  assert.equal(new Set(scenes.map(({ name }) => name)).size, scenes.length);
  for (const { name, about } of scenes) {
    assert.match(name, /^[a-z][a-z0-9-]*$/);
    assert.ok(about);
    assert.ok(usage().includes(`${name} `));
  }
});

test('no scene asks for the list', () => {
  assert.equal(parse([], '/base'), undefined);
});

test('scenes are played on an iPhone unless something else is asked for', () => {
  const order = parse(['store', 'packs', '--out', 'x'], '/base')!;
  assert.deepEqual(order.scenes.map(({ name }) => name), ['packs', 'store']);
  assert.deepEqual([order.out, order.size, order.isFlat], ['/base/x', 'iphone', false]);
  const other = parse(['store', '--out', '/y', '--size', 'desktop', '--flat'], '/base')!;
  assert.deepEqual([other.out, other.size, other.isFlat], ['/y', 'desktop', true]);
});

test('all leaves out what there is none of without WebGL', () => {
  assert.equal(parse(['all', '--out', 'x'], '/')!.scenes.length, scenes.length);
  assert.ok(parse(['all', '--flat', '--out', 'x'], '/')!.scenes.every(({ needsWebGL }) => !needsWebGL));
});

test('a wrong order is refused before anything starts', () => {
  for (const args of [['store'], ['nothing', '--out', 'x'], ['store', '--out', 'x', '--size', 'watch'], ['binder', '--out', 'x', '--flat'], ['store', '--what']]) {
    assert.throws(() => parse(args, '/'), UsageError, args.join(' '));
  }
});

test('pictures are named by scene, step, size and kind', () => {
  assert.deepEqual(fileNames('store', phone, ['']), ['store.png']);
  assert.deepEqual(fileNames('pack', flatDesktop, ['packs', 'cards']), ['pack-01-packs.desktop.flat.png', 'pack-02-cards.desktop.flat.png']);
});

test('only pictures of the same scene, size and kind make way for new ones', () => {
  for (const file of [...fileNames('pack', phone, ['packs', 'card-1']), 'pack.png']) assert.ok(isPictureOf('pack', phone, file), file);
  for (const file of ['packs.png', 'pack-01-packs.desktop.png', 'pack.flat.png', 'pack.md', 'pack-notes.png']) assert.ok(!isPictureOf('pack', phone, file), file);
  assert.ok(!isPictureOf('settings', phone, 'settings-todoist-broken.png'));
});
