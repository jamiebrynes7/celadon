import type { Texture } from 'three';
import type { OpenedPack } from '../api.ts';
import { Card } from '../gl/card.ts';
import { plainCard } from '../gl/plain.ts';
import type { World } from './world.ts';

/** The cards of one pack. */
export class Hand {
  readonly cards: Card[];
  readonly opened: OpenedPack;
  /** Resolves once every card has its picture. */
  readonly loaded: Promise<void>;
  isLoaded = false;
  /** How many cards, from the first, have left the stack. */
  gone: number;
  private world: World;
  private disposed = false;

  constructor(world: World, opened: OpenedPack, back: Texture) {
    this.world = world;
    this.opened = opened;
    this.gone = opened.seen;
    this.cards = opened.cards.map(() => new Card(back, opened.foil));
    this.cards.forEach((c, i) => {
      c.group.visible = false;
      // The summary brings the cards that were seen before in from the sides.
      if (i < this.gone) c.group.position.set((i % 2 ? 1 : -1) * world.view.w, 0.35, 0);
      world.scene.add(c.group);
    });
    this.loaded = this.load();
  }

  get infos() {
    return this.opened.cards;
  }

  get last() {
    return this.cards.length - 1;
  }

  private async load() {
    await Promise.all(this.cards.map((_, i) => this.loadCard(i)));
    this.isLoaded = true;
  }

  private async loadCard(i: number) {
    const { textures } = this.world, info = this.infos[i];
    const [picture, mask] = await Promise.all([textures.load(info.image), textures.load(info.mask, 'data')]);
    const art = picture ?? plainCard(info);
    // Foil on a plain card would shine around a Pokémon that isn't there.
    const foil = picture && mask;
    if (!foil) mask?.dispose();
    await textures.upload(art);
    if (foil) await textures.upload(foil);
    if (this.disposed) {
      art.dispose();
      foil?.dispose();
      return;
    }
    this.cards[i].setArt(art, foil);
  }

  step(dt: number) {
    for (const c of this.cards) if (c.group.visible) c.step(dt);
  }

  /** Sends the cards that are out off the bottom of the screen. */
  clear() {
    this.cards.forEach((c, i) => {
      Object.assign(c.to, { x: c.group.position.x * 1.2, y: -this.world.view.h, z: 0, rz: (i % 2 ? 1 : -1) * 0.3 });
      c.rate = 4.5;
    });
  }

  dispose() {
    this.disposed = true;
    for (const c of this.cards) {
      this.world.scene.remove(c.group);
      c.dispose();
    }
  }
}
