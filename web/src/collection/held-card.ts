import type { Object3D, Texture } from 'three';
import type { OwnedCard, Pocket } from '../api.ts';
import { ease } from '../easing.ts';
import { CARD_H, Card } from '../gl/card.ts';
import { plainCard } from '../gl/plain.ts';
import type { World } from '../opening/world.ts';
import { NEAR_Z, VEIL_Z, type BinderLayout } from './layout.ts';

/** Where a card lies in its pocket. */
export type Lying = { x: number; y: number; s: number };

/** Seconds that a card takes to slide out of its pocket before it comes closer. */
const SLIDE = 0.17;

/** A card on its way out of its pocket, held up, or on its way back. */
export class HeldCard {
  readonly pocket: number;
  readonly card: Card;
  private world: World;
  private time = 0;
  private isBack = false;
  private disposed = false;
  /** It slides down into its pocket. */
  private isIn = false;

  private constructor(world: World, parent: Object3D, pocket: number, card: Card, from: Lying) {
    this.world = world;
    this.pocket = pocket;
    this.card = card;
    Object.assign(card.to, { ...from, z: 0.12 });
    card.snap();
    parent.add(card.group);
  }

  /** Resolves once the small picture is there. The large one follows. */
  static async take(world: World, parent: Object3D, pocket: number, info: Pocket & { owned: OwnedCard }, foil: string, back: Texture, from: () => Lying) {
    const { textures } = world, { owned } = info;
    const [small, mask] = await Promise.all([textures.load(owned.small), textures.load(owned.mask, 'data')]);
    const card = new Card(back, foil);
    // Foil on a plain card would shine around a Pokémon that isn't there.
    if (!small) mask?.dispose();
    card.setArt(small ?? plainCard({ ...info, type: owned.type }), small && mask);
    const held = new HeldCard(world, parent, pocket, card, from());
    if (small) void held.sharpen(owned.image);
    return held;
  }

  private async sharpen(url?: string) {
    const { card, world: { textures } } = this, large = await textures.load(url), small = card.texture;
    if (!large) return;
    if (!this.disposed) await textures.upload(large);
    if (this.disposed) return large.dispose();
    card.setArt(large, card.mask);
    small?.dispose();
  }

  putBack() {
    this.isBack = true;
    this.time = 0;
  }

  /** Returns whether it's in its pocket again. */
  step(dt: number, from: Lying, near: BinderLayout['near']) {
    const { card, world: { lean, time } } = this, { to, group: { position: at } } = card;
    this.time += dt;
    const above = { x: from.x, y: from.y + CARD_H * from.s * 0.42, z: VEIL_Z + 0.35, s: from.s };
    if (!this.isBack && this.time > SLIDE) {
      Object.assign(to, { ...near, y: near.y + Math.sin(time * 1.3) * 0.05, z: NEAR_Z, rx: lean.x, ry: lean.y, rz: Math.sin(time * 0.7) * 0.012 });
      // It speeds up, and once it's there it follows the finger closely.
      card.rate += (13 - card.rate) * ease(3, dt);
    } else {
      Object.assign(to, above, { rx: 0, ry: 0, rz: 0 });
      card.rate = this.isBack ? 10 : 13;
      const isAbove = Math.hypot(at.x - above.x, at.y - above.y) < 0.35 * from.s * CARD_H && at.z < VEIL_Z + 0.75;
      if (this.isBack && isAbove) this.isIn = true;
      if (this.isIn) {
        Object.assign(to, from, { z: 0.1 });
        card.rate = 15;
      }
    }
    card.step(dt);
    return this.isIn && Math.hypot(at.x - from.x, at.y - from.y) < 0.02;
  }

  dispose() {
    this.disposed = true;
    this.card.group.removeFromParent();
    this.card.dispose();
  }
}
