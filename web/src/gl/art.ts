import type * as THREE from 'three';
import type { SetInfo, WrapperInfo } from '../api.ts';
import { plainBack, plainWrapper } from './plain.ts';
import type { Textures } from './textures.ts';

export type PackArt = { front: THREE.Texture; back: THREE.Texture };

/** The pictures that packs share. Each is loaded once and kept, because there are only a few. */
export class Art {
  private textures: Textures;
  private kept = new Map<string, Promise<THREE.Texture>>();

  constructor(textures: Textures) {
    this.textures = textures;
  }

  async pack({ set, wrapper }: { set: SetInfo; wrapper: WrapperInfo }): Promise<PackArt> {
    const [front, back] = await Promise.all([this.front(set, wrapper), this.back(set, wrapper)]);
    return { front, back };
  }

  private front(set: SetInfo, wrapper: WrapperInfo) {
    return this.get(wrapper.front, `${set.id} ${wrapper.id} front`, () => plainWrapper(set.name, wrapper, 'front'));
  }

  private back(set: SetInfo, wrapper: WrapperInfo) {
    return this.get(wrapper.back, `${set.id} ${wrapper.id} back`, () => plainWrapper(set.name, wrapper, 'back'));
  }

  cardBack(url?: string) {
    return this.get(url, 'card back', plainBack);
  }

  /** Falls back to a plain stand-in, which gives way once the image can be loaded. */
  private async get(url: string | undefined, standIn: string, draw: () => THREE.Texture) {
    const loaded = url && (await this.keep(url, () => this.textures.load(url)));
    return loaded || (await this.keep(standIn, async () => draw()))!;
  }

  private async keep(key: string, make: () => Promise<THREE.Texture | undefined>) {
    const kept = this.kept.get(key);
    if (kept) return kept;
    const making = make();
    this.kept.set(key, making as Promise<THREE.Texture>);
    const texture = await making;
    if (!texture) this.kept.delete(key);
    return texture;
  }
}
