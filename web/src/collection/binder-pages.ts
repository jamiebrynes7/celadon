import { Group, Vector2 } from 'three';
import type { BinderInfo } from '../api.ts';
import { ease } from '../easing.ts';
import type { World } from '../opening/world.ts';
import { PageMesh } from './leaf-mesh.ts';
import { PAGE_W } from './layout.ts';
import { paintPage, type PageArt } from './page-art.ts';
import { Binding, PER_PAGE, pagesFor } from './pages.ts';
import { Turning, type Leaf } from './turning.ts';

/** Pages are painted this many leaves ahead, and forgotten once they are further away than that. */
const AHEAD = 1;

type Painted = {
  /** What it was painted from. */
  key: string;
  art: PageArt;
  /** When to try the pictures that didn't load again. */
  retryAt: number;
};

/** Milliseconds until then. */
const RETRY = 10_000;

/** The pages in a binder. Only those near the open ones have pictures, and only those in view are drawn. */
export class BinderPages {
  readonly binding: Binding;
  readonly turning: Turning;
  private world: World;
  private info: BinderInfo;
  private leaves: { front: PageMesh; back: PageMesh }[];
  /** What each page shows, to tell when it has to be painted anew. */
  private keys: string[] = [];
  private painted = new Map<number, Painted>();
  private painting = false;
  private lean = { value: new Vector2() };
  /** Follows how many leaves are turned, so that none jumps to its new depth. */
  private depth: number;
  private disposed = false;

  constructor(world: World, sheets: Group, info: BinderInfo, isSpread: boolean, page: number) {
    this.world = world;
    this.binding = new Binding(pagesFor(info.pockets.length), isSpread);
    this.info = info;
    this.update(info);
    this.turning = new Turning(this.binding.leaves, this.binding.last, this.binding.turnedFor(page));
    this.depth = this.turning.turned;
    this.leaves = this.turning.leaves.map(() => {
      const [front, back] = ([1, -1] as const).map((side) => new PageMesh(info.foil, side, this.lean));
      sheets.add(front.mesh, back.mesh);
      return { front, back };
    });
  }

  /** The pages that show once every leaf has come to rest. */
  get showing() {
    return this.binding.showing(this.turning.turned);
  }

  update(info: BinderInfo) {
    this.info = info;
    this.keys = Array.from({ length: this.binding.pages }, (_, page) => JSON.stringify(this.pocketsOf(page)));
  }

  private pocketsOf(page: number) {
    return this.info.pockets.slice(page * PER_PAGE, (page + 1) * PER_PAGE);
  }

  private meshOf(page: number) {
    const { leaf, isLeft } = this.binding.placeOf(page), { front, back } = this.leaves[leaf];
    return isLeft ? back : front;
  }

  /** Whether the card in a pocket is out of it. */
  takeOut(pocket: number, isOut: boolean) {
    this.meshOf(Math.floor(pocket / PER_PAGE)).takeOut(pocket % PER_PAGE, isOut);
  }

  /** The pages that should have pictures, the ones that show first. */
  private get wanted() {
    const { binding, turning: { turned, inView: [from, to] } } = this, near: number[] = [];
    for (let leaf = Math.max(0, from - AHEAD); leaf <= Math.min(binding.leaves - 1, to + AHEAD); leaf++) {
      const { front, back } = binding.sidesOf(leaf);
      near.push(front, ...(back === undefined ? [] : [back]));
    }
    const middle = binding.isSpread ? 2 * turned - 0.5 : turned;
    return near.filter((page) => page < binding.pages).sort((a, b) => Math.abs(a - middle) - Math.abs(b - middle));
  }

  /** One page at a time, because painting takes a few milliseconds. */
  private paintNext() {
    const { wanted } = this;
    for (const [page, { art }] of this.painted) if (!wanted.includes(page)) {
      this.meshOf(page).show(undefined);
      forget(art);
      this.painted.delete(page);
    }
    if (this.painting) return;
    const now = performance.now();
    const next = wanted.find((page) => this.painted.get(page)?.key !== this.keys[page]) ?? wanted.find((page) => now > this.painted.get(page)!.retryAt);
    if (next !== undefined) void this.paint(next, this.keys[next]);
  }

  private async paint(page: number, key: string) {
    this.painting = true;
    try {
      const art = await paintPage(this.pocketsOf(page), this.binding.placeOf(page).isLeft);
      if (!this.disposed) await this.world.textures.upload(art.map);
      if (!this.disposed && art.mask) await this.world.textures.upload(art.mask);
      if (this.disposed) return forget(art);
      const before = this.painted.get(page);
      this.painted.set(page, { key, art, retryAt: art.isPartial ? performance.now() + RETRY : Infinity });
      this.meshOf(page).show(art);
      if (before) forget(before.art);
    } finally {
      this.painting = false;
    }
  }

  /** cover is the angle that the binder is open by, and sway how much it leans. */
  step(dt: number, cover: number, sway: number) {
    const { turning, leaves, world } = this;
    this.paintNext();
    turning.carry(cover);
    turning.step(dt);
    this.depth += (turning.turned - this.depth) * ease(8, dt);
    // The binder itself only leans a little, so the light makes up for it.
    this.lean.value.set(world.lean.y * 0.55 * sway, -world.lean.x * 0.55 * sway);
    const [from, to] = turning.inView, right = shadowOf(turning.leaves, 1), left = shadowOf(turning.leaves, -1);
    leaves.forEach(({ front, back }, i) => {
      const leaf = turning.leaves[i], isIn = i >= from && i <= to;
      front.mesh.visible = isIn && leaf.root < Math.PI - 0.01;
      back.mesh.visible = isIn && leaf.tip.x > 0.01;
      const cast = leaf.isMoving ? NONE : leaf.tip.x < Math.PI / 2 ? right : left;
      if (front.mesh.visible) front.step(dt, leaf, i - this.depth, cast);
      if (back.mesh.visible) back.step(dt, leaf, i - this.depth, cast);
    });
  }

  dispose() {
    this.disposed = true;
    for (const { front, back } of this.leaves) {
      front.dispose();
      back.dispose();
    }
    for (const { art } of this.painted.values()) forget(art);
  }
}

const NONE = { reach: 0, strength: 0 };

/** The shadow that turning leaves throw to the right (1) or the left (-1). */
function shadowOf(leaves: Leaf[], side: 1 | -1) {
  let shadow = NONE;
  for (const { isMoving, root, tip } of leaves) {
    const angle = (root + tip.x) / 2, reach = PAGE_W * Math.cos(angle) * side, strength = 0.55 * Math.sin(angle);
    if (isMoving && strength > shadow.strength) shadow = { reach: Math.max(reach, 0) + 1.5, strength: strength * (reach > 0 ? 1 : 0.4) };
  }
  return shadow;
}

function forget({ map, mask }: PageArt) {
  map.dispose();
  mask?.dispose();
}
