import { Spring, clamp } from '../easing.ts';

/** How far a leaf that can't be turned lifts when it's pulled. */
const GIVE = 0.3;
/** A leaf that would get this far by itself is turned when it's let go, in radians from where it lay. */
const ENOUGH = 1.35;
/** How quickly the outer edge of a leaf follows, in a hand and by itself. */
const HELD = 24, LOOSE = 6.2;
/** How far the side at the rings stays behind halfway, in radians. More than 1 would push it through the leaves below. */
const CURL = 1;
/** How much further the corner in the hand is than the other one. */
const TWIST = 0.34;
/** The corner that a leaf is turned by if no finger holds it, from -1 at the bottom to 1 at the top. */
const CORNER = -0.6;

/** How a leaf's angle grows from the rings, at 0, to the outer edge, at 1. */
const bent = (root: number, tip: number, at: number) => root + (tip - root) * at * Math.sqrt(at);
/** The same for the leaf's shader. If they differ, the edge that is drawn leaves the finger. */
export const BENT = 'float bent(float root,float tip,float at){ return root+(tip-root)*at*sqrt(at); }';

const rootFor = (tip: number, curl: number) => tip - curl * CURL * Math.sin(tip);

/** How far to the right the outer edge is, in widths of the page. */
export function edgeOf(tip: number, curl: number) {
  const steps = 12, root = rootFor(tip, curl);
  let x = 0;
  for (let i = 0; i < steps; i++) x += Math.cos(bent(root, tip, (i + 0.5) / steps)) / steps;
  return x;
}

/** The angle that puts the outer edge there. */
function tipFor(edge: number, curl: number) {
  let low = 0, high = Math.PI;
  for (let i = 0; i < 24; i++) {
    const middle = (low + high) / 2;
    if (edgeOf(middle, curl) > edge) low = middle;
    else high = middle;
  }
  return (low + high) / 2;
}

/**
 * A leaf on its rings. Its angles are 0 on the right and π on the left. It's
 * turned by its outer edge, and the side at the rings stays behind, so it bends.
 */
export class Leaf {
  readonly tip = new Spring(0, 0, LOOSE, 1);
  /** 1 while it's turned to the left, and -1 to the right. */
  private curl = new Spring(1, 1, 9, 1);
  private corner = new Spring(CORNER, CORNER, 9, 1);

  private carried = true;

  /** The cover carries it, so it's not up by itself. */
  get isCarried() {
    return this.carried;
  }

  /** Whether it's off the leaves below it, also while a finger holds it still. */
  get isMoving() {
    const { x, to, v } = this.tip;
    return Math.abs(x - to) > 0.002 || Math.abs(v) > 0.01 || (!this.isCarried && to > 0 && to < Math.PI);
  }

  /** The angle at the rings. */
  get root() {
    return clamp(rootFor(this.tip.x, this.curl.x), 0, Math.PI);
  }

  /** How much further the outer edge is at the top than halfway down. */
  get twist() {
    return TWIST * this.curl.x * this.corner.x * Math.sin(this.tip.x);
  }

  aim(angle: number, freq = LOOSE, curl = Math.sign(angle - this.tip.x), corner?: number) {
    const { tip } = this, isResting = !this.isMoving;
    this.carried = false;
    tip.to = angle;
    tip.freq = freq;
    if (curl) this.curl.to = curl;
    if (corner !== undefined) this.corner.to = corner;
    else if (isResting) this.corner.to = CORNER;
    // Neither shows while the leaf lies flat.
    if (isResting) for (const spring of [this.curl, this.corner]) spring.set(spring.to);
  }

  set(angle: number) {
    this.carried = true;
    this.tip.set(angle);
  }

  step(dt: number) {
    const { tip } = this;
    for (const spring of [tip, this.curl, this.corner]) spring.step(dt);
    // The other leaves are in the way.
    if (tip.x >= 0 && tip.x <= Math.PI) return;
    tip.x = clamp(tip.x, 0, Math.PI);
    tip.v = 0;
  }
}

/** The leaves of an open binder. Several can be on their way at once. */
export class Turning {
  readonly leaves: Leaf[];
  /** How many leaves can be turned. */
  readonly last: number;
  /** How many lie on the left, or are on their way there. */
  turned: number;
  /** Counts the times that every leaf was laid down, which takes them out of the hand. */
  private settled = 0;

  constructor(leaves: number, last: number, turned: number) {
    this.leaves = Array.from({ length: leaves }, () => new Leaf());
    this.last = last;
    this.turned = clamp(turned, 0, last);
    this.leaves.forEach((leaf, i) => leaf.set(this.restOf(i)));
  }

  private restOf(leaf: number) {
    return leaf < this.turned ? Math.PI : 0;
  }

  /** Returns whether that turns anything. */
  goTo(turned: number) {
    const before = this.turned;
    this.turned = clamp(turned, 0, this.last);
    this.leaves.forEach((leaf, i) => leaf.aim(this.restOf(i)));
    return this.turned !== before;
  }

  get hasBack() {
    return this.turned > 0;
  }

  get hasMore() {
    return this.turned < this.last;
  }

  /** Lays every leaf down at once, also one that a finger holds. That finger no longer does anything. */
  settle() {
    this.settled++;
    this.leaves.forEach((leaf, i) => leaf.set(this.restOf(i)));
  }

  /** The turned leaves lie on the cover, which is open by this angle, until someone turns them. */
  carry(angle: number) {
    this.leaves.forEach((leaf, i) => { if (leaf.isCarried) leaf.set(Math.min(this.restOf(i), angle)); });
  }

  /** A finger takes hold, at a height from -1 at the bottom to 1 at the top. The leaf it turns depends on which way it goes. */
  grab(height: number): Grip {
    let held: { leaf: Leaf; i: number; forward: boolean } | undefined;
    const since = this.settled;
    return {
      drag: (across) => {
        if (this.settled !== since) return;
        if (!held) {
          const forward = across < 0, i = forward ? this.turned : this.turned - 1, leaf = this.leaves[i];
          if (!leaf || across === 0) return;
          held = { leaf, i, forward };
        }
        const { leaf, i, forward } = held, went = Math.max(0, forward ? -across : across);
        const angle = i < this.last ? tipFor(1 - Math.min(2, went), 1) : GIVE * Math.tanh(went * 1.5);
        leaf.aim(forward ? angle : Math.PI - angle, HELD, forward ? 1 : -1, height);
      },
      release: (cancelled) => {
        if (!held || this.settled !== since) return false;
        const { leaf: { tip }, i, forward } = held, reach = tip.x + tip.v * 0.16;
        held = undefined;
        const isTurned = !cancelled && i < this.last && (forward ? reach : Math.PI - reach) > ENOUGH;
        return this.goTo(this.turned + (isTurned ? (forward ? 1 : -1) : 0));
      },
    };
  }

  /** The first and last leaf that can be seen at least in part. */
  get inView(): [number, number] {
    let from = this.turned - 1, to = this.turned;
    this.leaves.forEach((leaf, i) => {
      if (!leaf.isMoving) return;
      // What is below shows while the leaf is up.
      from = Math.min(from, i - 1);
      to = Math.max(to, i + 1);
    });
    return [Math.max(0, from), Math.min(this.leaves.length - 1, to)];
  }

  step(dt: number) {
    for (const leaf of this.leaves) leaf.step(dt);
  }
}

export type Grip = {
  /** The finger went this far, in widths of the page. The outer edge goes along with it. */
  drag(across: number): void;
  /** Returns whether a leaf was turned. */
  release(cancelled: boolean): boolean;
};
