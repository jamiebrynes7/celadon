import type { Object3D, Texture } from 'three';
import { ease } from '../easing.ts';
import { Card } from '../gl/card.ts';
import { FOIL_NAMES } from '../gl/foils.ts';
import { Pack } from '../gl/pack.ts';

/** How far the cards of a torn pack stick out of it. */
export const PEEK = 2.3;

/** A sealed or torn pack, gliding towards its place. */
export class ShelfPack {
  readonly pack: Pack;
  to = { x: 0, y: 0, z: 0, rx: 0, ry: 0, rz: 0, s: 1 };
  rate = 9;
  /** How far it is shaken away from where it glides, for this frame. */
  readonly rattle = { x: 0, y: 0, rz: 0 };
  /** 1 is long and thin. */
  squeeze = 0;
  private rattled = { x: 0, y: 0, rz: 0 };
  private parent: Object3D;
  private peeking: Card[] = [];
  private art?: { front: Texture; back: Texture };
  private seen = 0;

  constructor(parent: Object3D, wrinkle: Texture, front: Texture, back: Texture) {
    this.parent = parent;
    this.pack = new Pack(wrinkle);
    this.setArt(front, back);
    parent.add(this.pack.group);
  }

  /** Stand-ins give way to the real pictures once those are there. */
  setArt(front: Texture, back: Texture) {
    if (this.art?.front === front && this.art.back === back) return;
    this.art = { front, back };
    this.pack.setArt(front, back);
  }

  /** A card was seen. */
  get isTorn() {
    return this.seen > 0;
  }

  /** Once a card was seen the pack is torn, with the backs of up to three of the others showing. */
  showProgress(cards: number, seen: number, cardBack: Texture) {
    if (seen === this.seen) return;
    this.seen = seen;
    this.hideCards();
    this.pack.setTorn(this.isTorn);
    this.pack.layered = this.isTorn;
    const peeking = this.isTorn ? Math.min(3, cards - seen) : 0;
    for (let i = 0; i < peeking; i++) {
      // Only their backs show, so any foil will do.
      const c = new Card(cardBack, FOIL_NAMES[0]);
      Object.assign(c.to, { x: (i - 1) * 0.14, y: -0.45 + PEEK - i * 0.12, z: (1 - i) * 0.06, rz: (1 - i) * 0.035, s: 0.97 });
      c.flip.set(Math.PI);
      c.snap();
      this.pack.group.add(c.group);
      this.peeking.push(c);
    }
  }

  /** Moves it into another part of the scene, where it stays as it is on screen. */
  moveTo(parent: Object3D) {
    parent.attach(this.pack.group);
    this.parent = parent;
  }

  /** Its foil can't be seen any more, only the light that it has turned into. */
  set isLight(isLight: boolean) {
    this.pack.body.visible = !isLight;
    this.pack.strip.visible = !isLight && !this.isTorn;
  }

  set order(order: number) {
    this.pack.order = order;
    for (const c of this.peeking) c.group.renderOrder = order;
  }

  get showsCards() {
    return this.peeking.length > 0;
  }

  /** Takes the peeking cards away, when the real ones come out. */
  hideCards() {
    for (const c of this.peeking) {
      this.pack.group.remove(c.group);
      c.dispose();
    }
    this.peeking = [];
  }

  snap() {
    const { to, pack: { group } } = this;
    group.position.set(to.x, to.y, to.z);
    group.rotation.set(to.rx, to.ry, to.rz);
    group.scale.setScalar(to.s);
    this.rattled = { x: 0, y: 0, rz: 0 };
  }

  step(dt: number) {
    const k = ease(this.rate, dt), { to, pack: { group: g } } = this, { position: p, rotation: r } = g, { rattle, rattled } = this;
    p.x -= rattled.x;
    p.y -= rattled.y;
    r.z -= rattled.rz;
    p.set(p.x + (to.x - p.x) * k, p.y + (to.y - p.y) * k, p.z + (to.z - p.z) * k);
    r.set(r.x + (to.rx - r.x) * k, r.y + (to.ry - r.y) * k, r.z + (to.rz - r.z) * k);
    const s = g.scale.z + (to.s - g.scale.z) * k;
    g.scale.set(s * (1 - 0.65 * this.squeeze), s * (1 + 0.3 * this.squeeze), s);
    p.x += rattle.x;
    p.y += rattle.y;
    r.z += rattle.rz;
    this.rattled = { ...rattle };
  }

  /** Whether it has reached its place, more or less. */
  get isThere() {
    const { to, pack: { group: { position: p } } } = this;
    return Math.hypot(p.x - to.x, p.y - to.y, p.z - to.z) < 0.1;
  }

  dispose() {
    this.hideCards();
    this.parent.remove(this.pack.group);
    this.pack.dispose();
  }
}
