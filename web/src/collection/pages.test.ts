import assert from 'node:assert/strict';
import { test } from 'node:test';
import { Binding, pagesFor } from './pages.ts';

test('102 cards take twelve pages', () => assert.equal(pagesFor(102), 12));

for (const [name, isSpread, pages] of [['one page', false, 12], ['two pages', true, 12], ['two pages of an odd number', true, 7]] as const) {
  test(`every page can be reached with ${name} at a time`, () => {
    const binding = new Binding(pages, isSpread), seen = new Set<number>();
    for (let turned = 0; turned <= binding.last; turned++) {
      const showing = binding.showing(turned);
      assert.ok(showing.length > 0, `nothing shows after ${turned} leaves`);
      showing.forEach((page) => seen.add(page));
      // What shows is the back of the last turned leaf and the front of the next.
      const left = turned > 0 ? binding.sidesOf(turned - 1).back : undefined, right = turned < binding.leaves ? binding.sidesOf(turned).front : undefined;
      assert.deepEqual(showing, [left, right].filter((page) => page !== undefined && page < pages));
    }
    assert.equal(seen.size, pages);
    for (let page = 0; page < pages; page++) {
      assert.ok(binding.showing(binding.turnedFor(page)).includes(page), `page ${page} doesn't show`);
      const { leaf, isLeft } = binding.placeOf(page);
      assert.equal(binding.sidesOf(leaf)[isLeft ? 'back' : 'front'], page);
    }
  });
}

test('a page that was remembered from a larger binder is the last one', () => assert.equal(new Binding(12, false).turnedFor(40), 11));
